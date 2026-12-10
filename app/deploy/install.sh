#!/bin/sh
# Installs or updates BlogBERT on one VM. infra/app.bicep runs it as root through a managed run
# command; the VM agent talks to the Azure host, so it also works on the data VM with no internet.
# Env: ROLE (web|vault), APP_TGZ_B64 (the app/ folder as base64 tar.gz); web also needs
# LOG_ANALYTICS_WORKSPACE_ID, AZURE_SUBSCRIPTION_ID and KEY_VAULT_NAME.
set -eu
: "${ROLE:?}" "${APP_TGZ_B64:?}"

# First boot: wait until cloud-init has installed nginx and python3-venv.
cloud-init status --wait >/dev/null || true

root=/opt/blogbert
mkdir -p "$root"
rm -rf "$root/app.new"
mkdir "$root/app.new"
printf '%s' "$APP_TGZ_B64" | base64 -d | tar -xz -C "$root/app.new"
rm -rf "$root/app"
mv "$root/app.new" "$root/app"
chmod -R a+rX "$root/app"
units=/etc/systemd/system

case "$ROLE" in
  vault)
    install -m 644 "$root/app/vault/blogbert-vault.service" "$units/"
    systemctl daemon-reload
    systemctl enable blogbert-vault
    systemctl restart blogbert-vault
    ;;
  web)
    : "${LOG_ANALYTICS_WORKSPACE_ID:?}" "${AZURE_SUBSCRIPTION_ID:?}" "${KEY_VAULT_NAME:?}"
    [ -x "$root/venv/bin/pip" ] || python3 -m venv "$root/venv"
    "$root/venv/bin/pip" install --quiet --disable-pip-version-check -r "$root/app/web/requirements.txt"

    install -d -m 755 /etc/blogbert
    (umask 077; printf 'LOG_ANALYTICS_WORKSPACE_ID=%s\nAZURE_SUBSCRIPTION_ID=%s\nKEY_VAULT_NAME=%s\n' \
      "$LOG_ANALYTICS_WORKSPACE_ID" "$AZURE_SUBSCRIPTION_ID" "$KEY_VAULT_NAME" > /etc/blogbert/blogbert.env)
    rm -f /etc/blogbert/operator.env   # the token now comes from Key Vault

    install -m 644 "$root/app/web/blogbert-secrets.service" "$root/app/web/blogbert-web.service" "$units/"
    # nginx needs the TLS PEM that blogbert-secrets writes to /run/blogbert.
    install -d "$units/nginx.service.d"
    printf '[Unit]\nRequires=blogbert-secrets.service\nAfter=blogbert-secrets.service\n' > "$units/nginx.service.d/blogbert.conf"
    install -m 644 "$root/app/web/nginx-blogbert.conf" /etc/nginx/sites-available/blogbert
    ln -sf /etc/nginx/sites-available/blogbert /etc/nginx/sites-enabled/blogbert
    rm -f /etc/nginx/sites-enabled/default

    systemctl daemon-reload
    systemctl enable blogbert-secrets blogbert-web nginx
    systemctl restart blogbert-secrets
    nginx -t
    systemctl restart blogbert-web nginx
    ;;
  *) echo "unknown ROLE $ROLE" >&2; exit 2 ;;
esac
echo "BlogBERT $ROLE installed"
