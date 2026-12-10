# Scripts usage guide

Operator guide for every script in `scripts/`. Resource names come from the Interface Contract v1.0.
Environment: Azure for Students, `eastasia`, project RG `rg-blogbert-sec`.

## Prerequisites
- **PowerShell scripts:** Windows PowerShell 5.1 or PowerShell 7, `Az.Accounts`, `Az.Network`,
  `Az.Compute`, with `Connect-AzAccount` done once. `curl.exe` (built into Windows 10/11).
- **az scripts** (`deploy.ps1`, `teardown.ps1`, `check-usage.ps1`, `lift-quarantine.ps1`, `export_evidence.py`):
  Azure CLI, logged in, and the `log-analytics` extension for `export_evidence.py`
  (`az extension add --name log-analytics`). Install it before the run, because an install prompt blocks
  non-interactive runs.
- **`verify-traffic.sh`:** bash with coreutils `timeout` and `curl`. Git Bash on the laptop, Ubuntu on the VMs.
  The burst test uses `hey` if installed, otherwise `python3`/`python`.

Run every PowerShell script from the repo root, for example `.\scripts\start-demo.ps1`.

## Session flow
1. `start-demo.ps1` brings the firewall and VMs up and syncs your IP into the IP groups.
2. Run `verify-traffic.sh` from the laptop and from the VMs (see below).
3. `stop-demo.ps1` at the end of every session. Forgetting it is the main cost risk.

## Script reference

### `start-demo.ps1`
Allocates `afw-blogbert` (Basic, 3-argument `Allocate`), reads back its private IP, and reconciles all 4 UDRs
(`udr-app-default`, `udr-app-to-data`, `udr-data-default`, `udr-data-to-app`) to it. It then sets your public IP
as a `/32` in `ipg-admin-ips` and `ipg-demo-clients`. It starts `vm-data-01` and then `vm-app-01`, checks the effective
routes on both NICs, and smoke-tests `https://<ingress>/health` (`-k`, self-signed) through `pip-afw-ingress`.
```powershell
.\scripts\start-demo.ps1 -ExtraClientIps 203.0.113.10,198.51.100.20
```
- `-ExtraClientIps`: evaluator IPv4s kept in `ipg-demo-clients`. **Any entry not listed is removed on each run.**
- Your IP comes from `ifconfig.me`, falling back to `api.ipify.org`. The sentinel `198.51.100.254/32` is always kept.
- `ipg-trusted-partners` is not touched. Use the Partner API before/after steps in `demo-runbook.md`.

### `stop-demo.ps1`
Deallocates `afw-blogbert` (`Deallocate()` then `Set-AzFirewall`), reads it back to confirm no IP configurations and no
management configuration, then stops and deallocates both VMs and prints a UTC receipt.
```powershell
.\scripts\stop-demo.ps1
```
The receipt shows `$0.00/hr` for the firewall and VM compute. A safety net, `la-blogbert-autostop`
(`deploy.ps1 -Phase autostop`), does the same deallocation every night at 02:00 Asia/Karachi. **Public IPs, OS disks, Log Analytics,
storage and Logic App runs keep billing while stopped.**

### `check-usage.ps1`
Read-only by default. It shows the firewall state (loud warning if allocated), the VM power states, and month-to-date
cost by resource group (`az consumption usage list`, which can lag 24–48 h).
```powershell
.\scripts\check-usage.ps1
.\scripts\check-usage.ps1 -AutoStopIfIdle -IdleMinutes 60   # overnight watchdog
```
`-AutoStopIfIdle` runs `stop-demo.ps1` only when the firewall is allocated and its `Throughput` metric (verified live on `afw-blogbert`) shows no traffic for `-IdleMinutes`. If the metric has no data, it does **not** stop and warns.

### `deploy.ps1`
Phased Bicep deployment. `-WhatIf` runs `what-if` and creates nothing.
```powershell
.\scripts\deploy.ps1 -Phase governance -WhatIf     # subscription scope: rg-blogbert-gov, $50 budget
.\scripts\deploy.ps1 -Phase core -WhatIf           # infra/main.bicep, needs the SSH public key
.\scripts\deploy.ps1 -Phase siem                   # after the first AZFW* rows exist
.\scripts\deploy.ps1 -Phase rg-gov                 # RG $30 budget, "project" tag policy, guardrails
.\scripts\deploy.ps1 -Phase app                    # VMs running; installs the committed app/ by run command
.\scripts\deploy.ps1 -Phase autostop               # nightly 02:00 PKT stop Logic App
```
- `core` reads `~/.ssh/blogbert_ed25519.pub` (falling back to `.army/blogbert-build/keys/id_ed25519.pub`) unless you pass `-SshPublicKeyPath` and auto-detects `-OperatorIpCidr` unless overridden. Only an `ssh-ed25519` public key is accepted; a private key is refused.
- `governance` and `siem` need the alert recipients: `BLOGBERT_ALERT_EMAILS` (comma-separated) from the
  environment or the git-ignored `.env` at the repo root. They go through a temporary parameters file and
  the deployment output is suppressed, so the addresses are never printed.
- `siem` deploys `infra/siem-soar.bicep` disarmed by default; pass `-SoarArmed` to arm `la-blogbert-soar`.
  It also installs the Azure Firewall and Azure Activity Content Hub solutions (skipped once installed).
- `app` packs `HEAD:app` (`git archive`, so commit first) and runs `app/deploy/install.sh` on both VMs
  through managed run commands. Run `set-vault-secrets.ps1` before it.

### `set-vault-secrets.ps1`
Writes the operator token from `~/.ssh/blogbert-operator-token.txt` (or `-TokenPath`) to Key Vault with
`--file`, so the value is never on a command line or printed, and creates the self-signed PEM certificate
`blogbert-tls` if it is missing. Run after `core`, before `app`. vm-app-01 reads both at boot.
```powershell
.\scripts\set-vault-secrets.ps1
```

### `lift-quarantine.ps1`
Out-of-band recovery for the SOAR circuit breaker. In order:
1. Redeploys `infra/siem-soar.bicep` with `soarArmed=false` and verifies `parameters.armed=false` on `la-blogbert-soar`, so no new run can re-create the rule (`-DisarmFirst`, default on).
2. Deletes only `Deny-SOAR-Vault-CircuitBreaker` from `nsg-data`, and only when its priority is 110.
3. Verifies it is gone, waits `-SettleSeconds` (default 120) for in-flight runs, and checks again.
4. Calls `GET /api/v1/vault/status` through `pip-afw-ingress` over a fresh socket and requires `200`.
```powershell
.\scripts\lift-quarantine.ps1
```
Run it from an IP in `ipg-demo-clients` (`start-demo.ps1` sets that up).

### `teardown.ps1`
Ordered teardown for the Task 17 recreate proof. Without `-ConfirmDestroy` it prints the plan and exits 1.
```powershell
.\scripts\teardown.ps1                    # plan only, nothing deleted
.\scripts\teardown.ps1 -ConfirmDestroy    # executes
```
1. Deletes only the flow-log child `fl-blogbert-vnet` under `NetworkWatcherRG/NetworkWatcher_eastasia`.
2. Deletes `rg-blogbert-sec` (`az group delete --yes`).
3. Purges the soft-deleted `kv-blogbert-*` vault, whose name the rebuild reuses, and re-reads to confirm.
4. Deletes the subscription diagnostic setting `diag-activity-law-blogbert`.
5. Deletes the `BlogBERT *` custom roles whose only assignable scope is `rg-blogbert-sec`.

Every step re-reads after deleting and skips what is already gone, so a re-run finishes a partial teardown.
It never touches the watcher itself, `rg-blogbert-gov` or `IBA1`. Run `deploy.ps1 -Phase core` to rebuild.

### `export_evidence.py`
Exports a `VERIFIED_REPLAY` snapshot from `law-blogbert-sec` (`AZFWNetworkRule`, `AZFWApplicationRule`, `AZFWNatRule`,
`SecurityIncident`) to `app/web/replay-snapshot.json`. It records `capture_utc`, `workspace_name` and `mode: "verified_replay"`.
External (non-RFC 1918) IPs are masked as `<external-masked>`.
```bash
python scripts/export_evidence.py --hours 24
python scripts/export_evidence.py --self-test     # checks the masking rules, no Azure needed
```
If a table does not exist yet (for example `SecurityIncident` before the NRT rules fire), the export stops with an error.

### `verify-traffic.sh`
Allowed-vs-denied proof. It prints a UTC-stamped table with vantage, target, expected, observed, PASS/FAIL, and the layer
that enforces the result. It exits 1 if any check fails.
```bash
# Laptop: :80 redirect, :443 (-k), Partner API, and the 429 burst
./scripts/verify-traffic.sh --mode external --ingress-ip <pip-afw-ingress>
./scripts/verify-traffic.sh --mode external --ingress-ip <pip-afw-ingress> --partner-expect BLOCKED   # before the IP-group change

# vm-app-01: allowed + NSG outbound/inbound denies + firewall L7 denies
./scripts/verify-traffic.sh --mode app

# vm-data-01: local listeners + firewall air-gap deny
./scripts/verify-traffic.sh --mode vault

# vm-app-01, ONLY while SOAR is armed: triggers Sentinel NRT Rule 1 (deny-raw-db-bypass)
./scripts/verify-traffic.sh --mode attack --confirm-armed
```
- `--ingress-ip` can come from `BLOGBERT_INGRESS_IP` instead.
- The 429 test is an app-layer throttle check (nginx `limit_req`). It is **not** Azure DDoS mitigation; see `docs/ddos-protection-design.md`.

## Shared helpers
`blogbert-common.ps1` holds the names, `Connect-Blogbert`, the fresh firewall read, the presenter IP lookup,
`Get-BlogbertHttpCode` (fresh socket), `Invoke-BlogbertRetry`, and `Set-BlogbertIpGroup` (sentinel guard).
