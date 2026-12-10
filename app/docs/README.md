# BlogBERT app

All commands run from the repository root.

## Run locally (PowerShell)
```powershell
python -m venv .venv; .venv\Scripts\pip install -r app/web/requirements.txt

# terminal 1
$env:VAULT_DB_PATH = "$env:TEMP\blogbert-vault.db"; python app/vault/server.py

# terminal 2
$env:VAULT_BASE_URL = "http://127.0.0.1:5000"
$env:BLOGBERT_OPERATOR_TOKEN = "<any local value>"
.venv\Scripts\uvicorn app.web.main:app --port 8000
```

## Test
```powershell
.venv\Scripts\python -m pytest -v app/tests
```

## Environment variables
| Variable | Service | Default |
|---|---|---|
| `VAULT_DB_PATH` | vault | `/var/lib/blogbert-vault/vault.db` |
| `VAULT_PORT`, `PROBE_PORT` | vault | `5000`, `8081` |
| `VAULT_BASE_URL` | web | `http://10.11.2.4:5000` |
| `BLOGBERT_OPERATOR_TOKEN` | web | unset: all writes return 401 |
| `KEY_VAULT_NAME` | `fetch-secrets.sh` | required on `vm-app-01` |
| `BLOGBERT_MODE` | web | `replay` (the systemd unit sets `live`) |
| `LOG_ANALYTICS_WORKSPACE_ID` | web, live | workspace customer ID (GUID); without it live falls back to replay |
| `AZURE_SUBSCRIPTION_ID` | web, live | unset: route and quarantine state shown as unavailable |
| `AZURE_RESOURCE_GROUP` | web, live | `rg-blogbert-sec` |
| `BLOGBERT_ENV`, `BLOGBERT_PAID_PRODUCT_ENABLED`, `BLOGBERT_PUBLISH_ENABLED` | web | `azure-demo`, `0`, `0`; any other value stops startup |

## Deployment layout (expected by the unit files)
- Both VMs: this `app/` folder at `/opt/blogbert/app`, world-readable.
- `vm-data-01`: install `vault/blogbert-vault.service`. System `python3` only.
- `vm-app-01`: venv at `/opt/blogbert/venv` from `web/requirements.txt`; `web/blogbert-secrets.service`
  and `web/blogbert-web.service`; `web/nginx-blogbert.conf` as `/etc/nginx/sites-available/blogbert`, linked from `sites-enabled`.
- `/etc/blogbert/blogbert.env` (root, mode 600) holds `LOG_ANALYTICS_WORKSPACE_ID`,
  `AZURE_SUBSCRIPTION_ID` and `KEY_VAULT_NAME`. No secrets.
- At boot `blogbert-secrets.service` runs `web/fetch-secrets.sh`: the VM's managed identity reads
  `blogbert-operator-token` from Key Vault into `/run/blogbert/secrets.env` (tmpfs, root, mode 600).
  The web unit requires it, so the app never starts without its token and the token never touches disk.
- `infra/app.bicep` installs all of this with managed run commands (`deploy/install.sh`).

## Replay snapshot
`web/replay-snapshot.json` has the same shape as a live `GET /api/soc/telemetry` response, so an
export can save that body when its `mode` is `live` (`mode`, `fallback_reason` and `mitre` are recomputed).

| Key | Content |
|---|---|
| `status` | `captured`, or `pending_live_capture` for the placeholder |
| `captured_at`, `source` | UTC timestamp and origin |
| `firewall_logs` | rows of `time, table, action, rule, source, destination, port, protocol` |
| `incidents` | rows of `time, number, title, severity, status`, or `null` |
| `network` | `{routes: [{name, prefix, next_hop}], quarantine_active}`, or `null` |

Public IPv4 addresses are masked on the way out, in both modes.
