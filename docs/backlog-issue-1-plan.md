# Plan — backlog issue #1 (approved 2026-12-10)

Scope approved in [issue #1](https://github.com/Abdullah-Khan-Sherwani/Cloud-Computing-Final-Project/issues/1)
(last comment). A6 rehearsals stay with the owner. Order: $0 work first, then one live session on the
existing environment, then the A4 rebuild. Every session ends with `stop-demo.ps1` + `check-usage.ps1`.

| ID | What | Where | Verify |
|---|---|---|---|
| A3 | Activity log → `law-blogbert-sec` (subscription diagnostic setting); install the Content Hub solutions **Azure Firewall** and **Azure Activity** (deploys their packaged template, like the portal) | `infra/modules/activityLog.bicep` (called from `siem-soar.bicep`), `deploy.ps1 -Phase siem` | Each connector's own `IsConnectedQuery` returns `true`; portal shows Connected |
| D1 | Three policy assignments on `rg-blogbert-sec` only: deny public IPs on NICs, audit NSG on every subnet (`AuditIfNotExists`), allowed locations `eastasia` | `infra/rg-governance.bicep` | `az policy assignment list`; a NIC create with a public IP fails `RequestDisallowedByPolicy` (nothing is created) |
| A2/A5 | Secure score + top recommendations, Cost Management by resource and by `project` tag, Advisor; fix 1–2 recommendations that cannot affect the core | CLI/REST, results in `docs/verification-evidence.md` | Recorded output (empty/429 recorded as-is) |
| E1 | IP Groups `ipg-app-subnet`, `ipg-data-subnet`, `ipg-vnet` plus host groups `ipg-vm-app-01`, `ipg-vm-data-01` (each keeps the sentinel); every network and application rule uses them at the same precision as before; names unchanged | `infra/modules/firewallAndLogs.bicep` | what-if; live `verify-traffic.sh` all PASS; NRT incident still fires |
| C2 | Key Vault (RBAC, tagged, purge protection off, 7-day soft delete) holds `blogbert-operator-token`; vm-app-01 fetches it at boot with its managed identity into tmpfs (`/run/blogbert`); plaintext removed from the VM; firewall rule `allow-key-vault` (app subnet → vault FQDN, HTTPS) | `infra/modules/keyVault.bicep`, `firewallAndLogs.bicep`, `app/web/fetch-secrets.sh`, `scripts/set-vault-secrets.ps1` | 401 without token, 201 with it; no token on disk |
| C3 | Self-signed PEM certificate `blogbert-tls` created in Key Vault, fetched like C2; nginx on 443, `:80` → 301 https; DNAT `dnat-blogbert-ui-https` (:443, `ipg-demo-clients`) | `nginx-blogbert.conf`, `firewallAndLogs.bicep`, NSG port list, scripts (`-k`) | `curl -k https://<ip>/health` 200, `http://` 301 |
| C1 | App deploy as Bicep managed run commands (`Microsoft.Compute/virtualMachines/runCommands`), app archive passed as a parameter; fallback to SSH copy over :2222/:2223 if run command fails on the forced-tunnel VMs | `infra/app.bicep`, `app/deploy/install.sh`, `deploy.ps1 -Phase app` | Run command `Succeeded` on both VMs; app works |
| C4 | Nightly 02:00 Asia/Karachi stop with a system identity and a custom role (deallocate firewall + VMs only). Planned as an Automation runbook; Azure for Students refuses Automation accounts in every region it allows (`RequestDisallowedByAzure`), so it is a Logic App doing the same REST calls | `infra/auto-stop.bicep`, `deploy.ps1 -Phase autostop` | A real Logic App run deallocates everything; `check-usage.ps1` confirms |
| A4 | Export evidence, `teardown.ps1 -ConfirmDestroy` (flow log first, then RG, then purge the vault), recreate all phases, deploy app, set secrets, full re-verification | `scripts/teardown.ps1`, docs | Allowed/blocked, Next Hop, IP Flow Verify, NRT incident, SOAR 503 → `lift-quarantine.ps1` 200; durations recorded |

## Guardrails
- Never touch `IBA1`, `NetworkWatcherRG`/`NetworkWatcher_eastasia` (only the `fl-blogbert-vnet` child in A4), `rg-blogbert-gov`; the `governance` phase is not run.
- Rule and collection names stay identical (Sentinel NRT KQL and SOAR depend on them).
- Secrets go to Key Vault from files only; nothing secret is printed, logged or committed.
- Disarm SOAR before deleting `nsg-data` priority 110.

## Open items
- Next live session: narrow the `allow-key-vault` application rule source from `ipg-app-subnet` to `ipg-vm-app-01` (only vm-app-01 reads the vault); it changes a live firewall rule, so it waits for a deploy with the stack running.
