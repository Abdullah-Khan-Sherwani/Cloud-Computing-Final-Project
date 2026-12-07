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
