# Verification Evidence — BlogBERT Cloud Security Edition (Task 11)

- **Captured:** `2026-12-07` UTC (live deployment in `eastasia` on `Azure for Students`)
- **Sanitization:** Subscription IDs, operator tokens, SSH keys, and external public IPs are omitted or masked (`<external-masked>`).
- **Final idle state:** `afw-blogbert` deallocated (`0` IP configurations), `vm-app-01` and `vm-data-01` `PowerState/deallocated` (`$0.00/hr` compute and firewall burn).

## 1. Core Task 11 — Network Security (VNet, DDoS, Firewall)

### 1.1 VNet, Subnets, ASGs, Zero VM Public IPs & Independent NSGs
- Deployed `vnet-blogbert-ea` (`10.11.0.0/16`) with 4 child subnets (`AzureFirewallSubnet`, `AzureFirewallManagementSubnet`, `snet-app`, `snet-data`), 2 ASGs (`asg-blogbert-web`, `asg-blogbert-vault`), and 2 zero-public-IP `Standard_B2ats_v2` VMs (`vm-app-01` `10.11.1.4`, `vm-data-01` `10.11.2.4`) on 64 GiB Premium SSD P6 disks.
- **Independent Outbound NSG deny (`nsg-app` Priority `400`):**
  - `verify-traffic.sh --mode app` (`19:36:55Z`): outbound `:23`, `10.11.2.4:22`, `10.11.2.4:3389` -> `BLOCKED` (`PASS`).
  - Network Watcher `IP Flow Verify` (`vm-app-01`, Outbound TCP `1.1.1.1:23`): `access: Deny`, `ruleName: securityRules/Deny-Unsafe-Lateral-And-Cleartext`.
- **Independent Inbound NSG deny (`nsg-data` Priority `400`):**
  - `vm-data-01` local listener `http://127.0.0.1:8081/probe` -> `200 OK` (`PASS`, proves port is alive).
  - `afw-blogbert` logged `Allow` (`allow-nsg-inbound-probe`, 7 hits in `AZFWNetworkRule`).
  - `vm-app-01 -> http://10.11.2.4:8081/probe` -> `BLOCKED` (`PASS`).
  - Network Watcher `IP Flow Verify` (`vm-data-01`, Inbound TCP `10.11.1.4 -> 10.11.2.4:8081`): `access: Deny`, `ruleName: securityRules/Deny-NSG-Inbound-Test-8081`.

### 1.2 DDoS Protection & App-Layer Rate-Limit Proof
- Azure Infrastructure DDoS Protection active at `$0` on `pip-afw-ingress`.
- Paid DDoS Network Protection toggle validated via `what-if` (`enablePaidDdosPlan=true`): `1 to create` (`Microsoft.Network/ddosProtectionPlans/ddos-blogbert`), `$0.00` spent (not deployed). See `docs/ddos-protection-design.md`.
- Labeled Nginx app-layer rate-limit burst (`verify-traffic.sh --mode external`, `19:37:15Z`, 40 requests @ c=10 on `/health`): `200=30, 429=10` (`PASS`; explicitly labeled app-layer throttle, not Azure DDoS).

### 1.3 Azure Firewall Basic & Symmetric UDR Routing
- `afw-blogbert` (Basic SKU, private IP `10.11.0.4`) deployed with 4 symmetric UDRs (`rt-app`, `rt-data`).
- Network Watcher `show-next-hop` verified `nextHopType: VirtualAppliance`, `nextHopIpAddress: 10.11.0.4` for:
  - `vm-app-01 -> 10.11.2.4` and `-> 8.8.8.8` (`rt-app`)
  - `vm-data-01 -> 10.11.1.4` and `-> 8.8.8.8` (`rt-data`)
- Raw VNet Flow Logs (`fl-blogbert-vnet`, JSON v2, Traffic Analytics OFF) verified writing live `PT1H.json` blobs (`16.5 KB`, `17.9 KB`, `10.4 KB`) to `stblogberteewwnqoas4boy/insights-logs-flowlogflowevent`.

### 1.4 Allowed vs. Blocked Proof & Live BlogBERT App
- **Allowed:**
  - Public UI `GET /health` via `dnat-blogbert-ui` -> `200 OK`.
  - Partner API `:8443/partner/status` before IP group change -> `BLOCKED`; after adding operator `/32` to `ipg-trusted-partners` -> `200 OK` (`PASS`); restored sentinel-only afterward.
  - BlogBERT API write auth: `POST /api/v1/topics` without token -> `401`; with runtime operator token -> `201 Created` (ID `4` persisted in `vm-data-01` SQLite across `afw-blogbert` + `nsg-data`).
  - `vm-app-01 -> https://api.github.com/zen` -> `200 OK` (`allow-approved-https`).
  - Live read-only SOC telemetry (`GET /api/soc/telemetry` via `vm-app-01` Managed Identity): `HTTP 200`, `mode: live`, 50 real Firewall rows + live `rt-app` routes.
- **Blocked:**
  - `vm-data-01` air-gap `https://api.github.com/zen` -> `BLOCKED` (`deny-data-all-routed-egress`, 166 logged hits in `AZFWNetworkRule`).
  - `vm-app-01 -> https://pastebin.com`, `https://httpbin.org/get` -> `BLOCKED` (`deny-exfil-fqdns` in `AZFWApplicationRule`).
  - `vm-app-01 -> 10.11.2.4:5432` -> `BLOCKED` (`deny-raw-db-bypass`, 4 logged hits in `AZFWNetworkRule`).

## 2. Task 12 (SIEM) & Task 6 (Guarded SOAR)

- Deployed `infra/siem-soar.bicep`: Microsoft Sentinel onboarded on `law-blogbert-sec`, both NRT rules enabled (`BlogBERT-NRT-RawDB-Bypass`, `BlogBERT-NRT-Exfil-Blocked`), email alert `alert-blogbert-fw-deny` (`ag-blogbert-sec-email`) fired live emails to verified operator addresses.
- **Autonomous SOAR Containment (`soarArmed=true`):**
  - Controlled probe `verify-traffic.sh --mode attack --confirm-armed` (`19:43:41Z`) generated `deny-raw-db-bypass` logs in `AZFWNetworkRule`.
  - Sentinel raised Incident #1 (`BlogBERT-NRT-Exfil-Blocked`, `19:42:45Z`), Incident #2 (`BlogBERT-NRT-RawDB-Bypass`, High, `19:47:17Z`), and Incident #3 (`BlogBERT-NRT-Exfil-Blocked`, `19:47:14Z`).
  - Automation Rule (`Run la-blogbert-soar on raw DB bypass`) invoked `la-blogbert-soar` (`Succeeded`, `19:47:51Z`), which autonomously wrote `nsg-data` Priority `110` (`Deny-SOAR-Vault-CircuitBreaker`, `10.11.1.4/32 -> 10.11.2.4/32:5000`) and posted an audit comment to Incident #2.
  - Containment proof (`19:49:26Z`): fresh-socket `GET /api/v1/vault/status` and `POST /api/v1/topics` returned `503 vault_unreachable_or_quarantined`; `vm-data-01` `127.0.0.1:5000/health` remained `200 OK`; `IP Flow Verify` returned `access: Deny`, `ruleName: securityRules/Deny-SOAR-Vault-CircuitBreaker`.
- **Out-of-Band Recovery (`scripts/lift-quarantine.ps1`):**
  - Disarmed `la-blogbert-soar` (`parameters.armed=false`), removed only Priority `110`, verified absence after settle wait, and confirmed fresh `GET /api/v1/vault/status` returned `200 OK` (`19:52:21Z`).
- **Dated Replay Snapshot:** `scripts/export_evidence.py --hours 24` wrote `app/web/replay-snapshot.json` (50 masked Firewall rows, 3 Sentinel incidents, `rt-app` routes); `pytest -q app/tests` passed `21/21`.

## 3. Task 17 (Bicep IaC) & Task 18 (Cost Governance & Policy)

- **Budgets:** Subscription `$50/mo` budget (`budget-sub-blogbert-50` in durable `rg-blogbert-gov`) and RG `$30/mo` budget (`budget-rg-blogbert-30`) live with verified email Action Group.
- **Azure Policy (`policy-require-project-tag`):**
  - Negative proof: creating untagged NSG `nsg-policy-negative-test` in `rg-blogbert-sec` failed with `RequestDisallowedByPolicy` (`policy-require-project-tag`).
  - Positive/compatibility proof: `scripts/deploy.ps1 -Phase core -WhatIf` passed cleanly with `policy-require-project-tag` enforced (no Firewall Policy tag conflict).
- **Lifecycle & Cost Discipline:**
  - `scripts/teardown.ps1` dry-run printed safe ordered plan (`fl-blogbert-vnet` child first, then `rg-blogbert-sec`; never touches `NetworkWatcher_eastasia`, `rg-blogbert-gov`, or `IBA1`) and exited `1`.
  - Full `stop-demo.ps1` (`20:03:54Z`) -> `start-demo.ps1` (`20:16:57Z`, `afw-blogbert` `10.11.0.4`, 4 UDRs reconciled, effective routes verified, `GET /health = 200`) -> final `stop-demo.ps1` (`20:25:08Z`) -> `check-usage.ps1` (`20:25:11Z`) all exited `0`.
  - Live Firewall `Throughput` metric confirmed (`az monitor metrics list`) for `-AutoStopIfIdle`.

## 4. Backlog issue #1 enhancements (`2026-12-10` UTC)

Plan: `docs/backlog-issue-1-plan.md`. Key Vault shown as `kv-blogbert-<suffix>`; ingress IP as `<ingress-ip>`.

### 4.1 Guardrails (D1), Sentinel connectors (A3), posture and cost (A2/A5)
- **D1:** `rg-governance.bicep` assigned `policy-deny-nic-public-ip`, `policy-audit-subnet-nsg`, `policy-allowed-locations` (`eastasia`) to `rg-blogbert-sec` only (deploy `38 s`).
  - Negative proof (`10:12:43Z`): tagged `nic-policy-negative-test` with a public IP -> `403 RequestDisallowedByPolicy` (`policy-deny-nic-public-ip`); nothing created.
  - Compliance scan (`748 s`): both NICs and every resource Compliant for public IP and locations; subnet-NSG audit lists 4 subnets (the two firewall subnets cannot take an NSG; `snet-app`/`snet-data` have NSGs, but the built-in AuditIfNotExists reads a Defender assessment the free tier does not produce).
- **A3:** Content Hub solutions `Azure Firewall` and `Azure Activity` (`3.2.2`) installed by `deploy.ps1 -Phase siem`; subscription activity log -> `law-blogbert-sec` (`diag-activity-law-blogbert`). Connector `IsConnectedQuery`: `AzureActivity`, `AZFWApplicationRule`, `AZFWNetworkRule` all `True`.
- **A2 (Defender, Foundational CSPM):** secure score API and `Microsoft.Security/assessments` return empty on this offer; the Defender default initiative (policy states) lists for BlogBERT: Logic App resource logs, storage shared-key/network rules, VNet DDoS plan, VM vulnerability assessment, JIT, backup, encryption at host, Guest Configuration, trusted launch.
  - The new vault added three Defender recommendations (`13:14Z`): *Key Vault firewall should be enabled* (fixed in 4.5: data plane denied except the firewall egress and the operator IP), *purge protection should be enabled* (left off on purpose so `teardown.ps1` can purge and a rebuild reuses the name), *private endpoint should be configured* (skipped: a private endpoint and its DNS zone add standing cost; the firewall ACL covers the same exposure for this demo).
  - Fixed two without touching the network path: `diag-la-blogbert-soar` (and `diag-la-blogbert-autostop`) send `WorkflowRuntime` to `law-blogbert-sec` -> `la-blogbert-soar` now Compliant; `alert-blogbert-service-health` (Service Health -> `ag-blogbert-sec-email`, an Advisor item).
- **A5 (Cost Management, month to date `10:20Z`, USD):** by resource: `IBA1` disks `6.41`, `IBA1` public IP `1.11`, `pip-afw-*` `0.57`, `afw-blogbert` `0.27`, scheduled query rules `0.11`, Logic Apps `<0.01`. By `project` tag: untagged `7.52` (IBA1), `blogbert-task11` `0.94`. `check-usage.ps1` subscription figure still lags at `0.00`.
- **Advisor (19 recommendations):** NAT gateway for outbound, D-series/Trusted Launch for VMs, firewall metrics alerting, VMSS Flex, ZRS storage, zonal disks, multi-zone firewall, Service Health alert (done).
  - *What we'd change in production:* Firewall Standard/Premium across zones with metric alerts, Trusted Launch VMs with encryption at host and JIT, Defender for Servers plan for vulnerability assessment, ZRS storage with shared keys disabled, DDoS Network Protection on the VNet. Kept out here because each adds standing cost or touches the Task 11 data path on a Students budget.

### 4.2 Firewall IP Groups (E1), Key Vault (C2), TLS (C3), scripted app deploy (C1)
- **E1:** `ipg-app-subnet`, `ipg-data-subnet`, `ipg-vnet` and the host groups `ipg-vm-app-01`, `ipg-vm-data-01` (each keeps the `198.51.100.254/32` sentinel) are the sources/destinations of every network and application rule; host rules (`allow-web-to-vault`, `allow-nsg-inbound-probe`, destination of `deny-raw-db-bypass`) stay `/32`. Rule and collection names unchanged, so the NRT KQL and SOAR matched live (incidents below).
- **C2:** `kv-blogbert-<suffix>` (RBAC, soft delete 7 d, purge protection off, tagged, audit logs -> `law-blogbert-sec`); `vm-app-01` identity holds Key Vault Secrets User only. `set-vault-secrets.ps1` stored `blogbert-operator-token` from file (`20 s`, idempotent rerun). Firewall app rule `allow-key-vault` (`ipg-app-subnet` -> vault FQDN:443).
  - On `vm-app-01`: `blogbert-secrets.service` writes `/run/blogbert/secrets.env` (tmpfs, dir `700`, file `600`) before the app starts; `/etc/blogbert/operator.env` removed (only `blogbert.env`, `600`, remains). Token digest prefix in tmpfs matched the local file (value never printed).
  - `POST /api/v1/topics`: no token `401`, wrong token `401`, vault token `201`. After `az vm restart vm-app-01`: `https /health 200` at `+29 s`, vault token `201`.
- **C3:** self-signed `blogbert-tls` (CN `blogbert-demo`, RSA 2048, PEM, 12 months) created in Key Vault, fetched to `/run/blogbert/tls.pem`. DNAT `dnat-blogbert-ui-https` (`ipg-demo-clients` -> `:443`). `curl -k https://<ingress-ip>/health` -> `200`; `http://<ingress-ip>/health` -> `301` to https.
- **C1:** `deploy.ps1 -Phase app` packs committed `app/` and installs it with managed run commands (`install-blogbert` on both VMs, works on the air-gapped `vm-data-01`): `1.2 min`, both exit `0`.
- **verify-traffic.sh (https):** external `4/4 PASS` (`:80` 301, `:443` 200, partner BLOCKED, burst `200=34`, `429=6`); app `8/8 PASS`; vault `3/3 PASS`.
- **Routing:** next hop `vm-app-01 -> 10.11.2.4` = `VirtualAppliance 10.11.0.4`; IP Flow Verify data `:5432` from app -> Deny (`Deny-RawDB-Inbound`), `:5000` -> Allow (`Allow-Web-To-Vault`).

### 4.3 SOAR cycle and auto-stop (C4)
- Armed (`11:36:18Z`), attack probe `11:36:33Z` BLOCKED. Incident #4 `BlogBERT-NRT-Exfil-Blocked` (Medium, `11:38:31Z`), Incident #5 `BlogBERT-NRT-RawDB-Bypass` (High, `11:41:09Z`, `+4 m 36 s`).
- `la-blogbert-soar` run `11:41:33-37Z` Succeeded: `Open_vault_circuit_breaker` Created, `Comment_contained` OK. `nsg-data` priority `110` present `11:41:41Z`; `vault/status` `503` at `11:41:59Z`; IP Flow Verify `:5000` -> Deny (`Deny-SOAR-Vault-CircuitBreaker`).
- `lift-quarantine.ps1` (`3.3 min`): disarmed, rule removed, `200 OK` at `11:45:54Z`.
- **C4:** Automation accounts are blocked on Azure for Students in every region (`eastasia` BadRequest; the six offered regions `RequestDisallowedByAzure`), so `la-blogbert-autostop` (Logic App, 02:00 Pakistan Standard Time, custom least-privilege role on the RG) does the same stop as `stop-demo.ps1`. Real stop on the live stack (pre-rebuild Logic App, deleted with the RG in 4.4): triggered `11:46:10Z`, run Succeeded in `15 s`; VMs deallocated by `11:53Z`, firewall `0` IP configurations and `Succeeded` by `11:59:49Z`; `check-usage.ps1` (`12:00:13Z`) OK.
  - The rebuilt Logic App ran once on creation (`12:34:39Z`; every action `403 Forbidden` because its role assignment was still propagating, so nothing was stopped): a Recurrence trigger without `startTime` fires when saved. Fixed with a past `startTime`; re-proof on the rebuilt stack in 4.5.
- Replay snapshot refreshed before the rebuild (`export_evidence.py --hours 24`: 50 masked rows, incidents #4 and #5).

### 4.4 Full rebuild from templates (A4)
- **Before delete:** replay snapshot exported (above); SOAR disarmed and priority `110` absent.
- **Delete:** `teardown.ps1 -ConfirmDestroy` (`12:14:33Z`): `fl-blogbert-vnet` child deleted (re-check returned `ResourceNotFound`), `rg-blogbert-sec` deleted `12:19:38Z`, soft-deleted `kv-blogbert-<suffix>` purged; **`5.5 min`** total. `NetworkWatcher_eastasia`, `rg-blogbert-gov`, `IBA1` untouched.
- **Recreate** (same names, RG, region): `core` **`11.6 min`** (RG, `law-blogbert-sec`, VNet, firewall allocated, VMs, Key Vault), `siem` `<1 min`, `rg-gov` `0.7 min`, `set-vault-secrets.ps1` `0.4 min`, `autostop` `0.6 min`, `app` `1.2 min` (run commands exit `0` on both fresh VMs) -> about **`16 min`** from empty RG to working app (`12:36:31Z`).
- **Workspace recovery:** recreating `law-blogbert-sec` under the same name brought back its data: `AZFWNetworkRule` 485, `AZFWApplicationRule` 300, `AzureActivity` 1068 rows, the Content Hub solutions and the incident history (#1-#5).
- **Re-verification on the rebuilt stack:**
  - `verify-traffic.sh` external `4/4 PASS` (`12:37:55Z`; `:80` 301, `:443` 200, partner BLOCKED, burst `200=34`, `429=6`), app `8/8 PASS`, vault `3/3 PASS`.
  - `POST /api/v1/topics`: no token `401`, wrong `401`, vault token `201`; `/etc/blogbert` holds only `blogbert.env` (`600`), `operator.env` absent, `/run/blogbert` tmpfs (`700`/`600`); `blogbert-secrets`, `blogbert-web`, `nginx` active.
  - Next hop `vm-app-01 -> 10.11.2.4` and `vm-data-01 -> 8.8.8.8` = `VirtualAppliance 10.11.0.4`; IP Flow Verify `:5432` Deny (`Deny-RawDB-Inbound`), `:5000` Allow (`Allow-Web-To-Vault`).
  - Guardrails: `policy-allowed-locations`, `policy-deny-nic-public-ip`, `policy-audit-subnet-nsg`, `policy-require-project-tag` assigned; connector tables receiving fresh rows.
  - SOAR: armed `12:42:14Z`, probe `12:42:30Z`; Incident #7 `BlogBERT-NRT-RawDB-Bypass` (High, `12:45:57Z`, `+3 m 27 s`; #6 Exfil-Blocked from the app-mode run); `la-blogbert-soar` `12:46:21-25Z` Succeeded (`Open_vault_circuit_breaker` Created, `Comment_contained` OK); priority `110` present `12:46:53Z`; `vault/status` `503` at `12:47:22Z`; IP Flow Verify `:5000` Deny (`Deny-SOAR-Vault-CircuitBreaker`).
  - `lift-quarantine.ps1`: disarmed, rule verified absent, `200 OK` at `12:51:00Z`.
- **Final state:** `stop-demo.ps1` (`12:51:11Z`, `8.9 min`) -> `check-usage.ps1` (`13:00:21Z`): `afw-blogbert` deallocated, both VMs `PowerState/deallocated`. Measured: start `15.1 min` (session 1, incl. https retries), stop `8.9 min`, auto-stop run `15 s` + about `13 min` to full deallocation.

### 4.5 Audit fixes, live re-check on the rebuilt stack (`2026-12-10` UTC, `15:41`-`16:19Z`)
- **Auto-stop never fires on deploy:** with a past `startTime` (commit "Keep the auto-stop trigger from firing on deploy") the `autostop` phase was redeployed twice while deallocated (`15:23Z`, `15:35Z`) and disabled/enabled once (`15:42Z`): no new run; next run `21:00Z` (02:00 PKT).
- **Auto-stop re-proof (C4):** triggered `la-blogbert-autostop` manually at `16:12:14Z` on the running stack. Run Succeeded in `12 s` (`Get_firewall`, `Deallocate_firewall`, `Deallocate_vm_app_01`, `Deallocate_vm_data_01` all `OK`). Both VMs were deallocated by `16:13:12Z`. At `16:18:16Z` `afw-blogbert` showed provisioning `Succeeded`, `0` IP configurations and no management configuration (about `6 min` in all). `stop-demo.ps1` (`16:19:25Z`) found nothing left to stop.
- **E1 precision:** `deny-raw-db-bypass` `ipg-app-subnet -> ipg-vm-data-01`; `allow-web-to-vault`, `allow-nsg-inbound-probe` `ipg-vm-app-01 -> ipg-vm-data-01`. Both host groups hold the VM `/32` plus the sentinel. `verify-traffic.sh` external `4/4 PASS` (`16:10:10Z`; burst `200=37`, `429=3`), app `8/8 PASS`, vault `3/3 PASS`.
- **Key Vault network ACL:** default `Deny`, bypass `AzureServices`, two IP rules (firewall egress address, operator IP).
  - The core deploy took `11.0 min` and allocated the firewall.
  - Operator side, deny: once the operator IP was removed, `az keyvault secret list` returned `403 ForbiddenByFirewall`.
  - Operator side, recovery: `set-vault-secrets.ps1` added the current IP back and stored the token (`22 s`).
  - VM side: `vm-app-01` fetched both secrets at boot through the firewall (`blogbert-secrets` `15:59:23-25Z`, first try).
- **Fail-closed boot (fetch-secrets, unit):**
  - Stub tests: an unreadable or empty secret exits `1` and writes no file.
  - Live test: the firewall egress IP was removed from the vault and `vm-app-01` restarted. `blogbert-secrets` stayed `activating`, `blogbert-web` and `nginx` held queued `start waiting` jobs, https was down, and the journal showed `cannot read blogbert-operator-token`. Once the IP was restored (`16:09:40Z`), https returned `200` at `16:09:46Z` and the vault token gave `201`.
  - A dummy unit pair on systemd 255 showed that `Restart=on-failure` drops the dependants' jobs, so the retry loops inside `ExecStart` instead (commit "Retry the Key Vault fetch inside one start so web and nginx wait").
- **Run-command re-PUT:** deploying the `app` phase twice with the same archive re-ran `install.sh` on both VMs (instance-view start times `16:03:36Z`, `16:03:48Z`, after the first deploy ended at `16:03:20Z`). The archive is about `87 KB`, against a `@maxLength(120000)` set under the 128 KiB per-variable limit.
- **Role assignments** are named `guid(scope, principalId, role)`. The old assignments were deleted once and redeployed under the new names (playbook, auto-stop, `vm-app-01`).
- **HSTS:** `Strict-Transport-Security: max-age=31536000` on `:443`. Token `401`/`401`/`201`.
- **Final state:** `check-usage.ps1` (`16:19:26Z`): `afw-blogbert` deallocated (OK), both VMs `PowerState/deallocated`.
