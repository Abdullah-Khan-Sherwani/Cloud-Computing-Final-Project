# App deploy

`scripts/deploy.ps1 -Phase app` packs the committed `app/__init__.py`, `app/web` and `app/vault`
(`git archive HEAD:app`, LF endings) as base64 and deploys `infra/app.bicep`, which creates one managed run command per VM, data VM first.
Each runs `install.sh` with:

| Variable | Role | Meaning |
|---|---|---|
| `ROLE` | both | `vault` (vm-data-01) or `web` (vm-app-01) |
| `APP_TGZ_B64` | both | that archive as base64 tar.gz (about 87 KB of the 120,000-character limit) |
| `LOG_ANALYTICS_WORKSPACE_ID`, `AZURE_SUBSCRIPTION_ID`, `KEY_VAULT_NAME` | web | written to `/etc/blogbert/blogbert.env` (root, 600, no secrets) |

What `install.sh` does:

1. Waits for cloud-init (nginx and python3-venv come from it), unpacks to `/opt/blogbert/app`.
2. `vault`: installs and restarts `blogbert-vault.service` (stdlib only).
3. `web`: creates the venv and installs `web/requirements.txt` through the firewall, writes
   `blogbert.env`, removes the old plaintext `operator.env`, installs `blogbert-secrets` and
   `blogbert-web`, makes nginx require `blogbert-secrets`, enables the site and restarts all three.

At boot `blogbert-secrets` fetches the token and the TLS PEM from Key Vault into `/run/blogbert`
(tmpfs). It retries inside one start for up to 14 minutes (`TimeoutStartSec`); until it succeeds, the web
app and nginx wait (their start jobs stay queued).

If the retries give up (for example, the VM was started by hand while the firewall was deallocated,
so it had no route to the vault), all three units stay down until restarted. Once the firewall is
up, run `sudo systemctl restart blogbert-secrets blogbert-web nginx` on vm-app-01 (or restart the
VM); `scripts/start-demo.ps1` avoids this by allocating the firewall before starting the VMs.

Run `scripts/set-vault-secrets.ps1` before the first app deploy; without the secrets the web role's
install fails once those retries run out.
