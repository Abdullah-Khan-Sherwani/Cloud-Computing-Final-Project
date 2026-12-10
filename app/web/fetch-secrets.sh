#!/bin/sh
# Boot step on vm-app-01 (blogbert-secrets.service): reads the operator token and the TLS key and
# certificate (one PEM) from Key Vault with the VM's managed identity and writes them to tmpfs, so no
# secret is stored on disk. Needs KEY_VAULT_NAME.
set -eu
: "${KEY_VAULT_NAME:?set in /etc/blogbert/blogbert.env}"
OUT=/run/blogbert
umask 077
mkdir -p "$OUT"

# IMDS is link-local, so it does not cross the firewall; the vault call does (rule allow-key-vault).
access_token=$(curl -sf --retry 10 --retry-delay 6 --retry-all-errors -H Metadata:true \
  "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fvault.azure.net" \
  | python3 -c 'import json, sys; print(json.load(sys.stdin)["access_token"])')

# The bearer header goes in on stdin, never on a command line.
secret() {
  printf 'Authorization: Bearer %s' "$access_token" \
    | curl -sf --retry 10 --retry-delay 6 --retry-all-errors -H @- \
      "https://$KEY_VAULT_NAME.vault.azure.net/secrets/$1?api-version=7.4" \
    | python3 -c 'import json, sys; sys.stdout.write(json.load(sys.stdin)["value"])'
}

printf 'BLOGBERT_OPERATOR_TOKEN=%s\n' "$(secret blogbert-operator-token)" > "$OUT/secrets.env.tmp"
mv "$OUT/secrets.env.tmp" "$OUT/secrets.env"
secret blogbert-tls > "$OUT/tls.pem.tmp"
mv "$OUT/tls.pem.tmp" "$OUT/tls.pem"
