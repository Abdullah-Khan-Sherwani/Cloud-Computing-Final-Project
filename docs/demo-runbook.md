# Demo runbook — BlogBERT Cloud Security Edition (Task 11)

- **Date:** 2026-12-08 · **Length:** 10 minutes, plus Q&A
- **Placeholders:** `<INGRESS_IP>` = `pip-afw-ingress` address. `<MY_IP>` = presenter public IP. Look up both at the time. Never commit real values.
- **Secrets:** the SSH private key (`~/.ssh/blogbert_ed25519`) and operator write token (`~/.ssh/blogbert-operator-token.txt`) live outside git with owner-only permissions. Never commit or print their values.
- **Run from:** the repository root, in PowerShell (for `.ps1`) or Git Bash (for `.sh`).

---

## 1. Pre-flight (T−30 min)

Firewall stays deallocated until 30 minutes before the evaluation, to avoid paying for idle hours.

| # | Step | Command | Expect |
|---|---|---|---|
| 1 | Start the stack | `.\scripts\start-demo.ps1 -ExtraClientIps <evaluator IPs>` | Startup receipt, smoke test 200 |
| 2 | Check usage | `.\scripts\check-usage.ps1` | Firewall allocated (expected now), both VMs running |
| 3 | Arm SOAR | `.\scripts\deploy.ps1 -Phase siem -SoarArmed` | `la-blogbert-soar` parameter `armed` set to `true` |
| 4 | Baseline traffic | `verify-traffic.sh` commands below (laptop, then both VMs) | All rows PASS |
| 5 | Pre-save replay | `python scripts/export_evidence.py --hours 24` | Snapshot written (backup for Sentinel delay) |

**https down after a manual VM start?** vm-app-01 gives up fetching its Key Vault secrets after 14
minutes without a route (firewall deallocated). With the firewall up, restart the VM or run
`sudo systemctl restart blogbert-secrets blogbert-web nginx` on it (see `app/deploy/docs/README.md`).

**Nightly stop.** `la-blogbert-autostop` deallocates the firewall and both VMs every night at 02:00 PKT
(21:00 UTC). For a session that runs past 02:00, disable it first and enable it afterwards (a deploy of
the `autostop` phase also re-enables it; neither fires a run):

```powershell
az resource invoke-action -g rg-blogbert-sec --resource-type Microsoft.Logic/workflows -n la-blogbert-autostop --action disable   # or enable
```

Pre-flight baseline (Git Bash on the laptop, then on the VMs):

```bash
./scripts/verify-traffic.sh --mode external --ingress-ip <INGRESS_IP>
ssh -p 2222 azureuser@<INGRESS_IP>        # vm-app-01 (admin IP group only)
./scripts/verify-traffic.sh --mode app    # on vm-app-01
ssh -p 2223 azureuser@<INGRESS_IP>        # vm-data-01 (admin IP group only)
./scripts/verify-traffic.sh --mode vault  # on vm-data-01
```

Before the demo, confirm `ipg-trusted-partners` does **not** yet contain `<MY_IP>`. Then `:8443` returns BLOCKED for the "before" check.

---

## 2. 10-minute choreography

| Time | Segment | What you show | Proof on screen |
|---|---|---|---|
| 0:00–1:00 | **Story** | BlogBERT: a B2B SEO content pipeline for an industrial client (synthetic *Mehran Metal Containers* data). Two real threats: data exfiltration via SSRF (T1041) and lateral movement into the token vault (T1210/T1021). | Title slide, one sentence per threat |
| 1:00–2:00 | **Architecture** | VNet `vnet-blogbert-ea` (4 subnets), Basic firewall, 4 UDRs, two NSGs with ASGs, zero public IPs on VMs | Diagram; `Get-AzEffectiveRouteTable` output (pre-saved) |
| 2:00–3:30 | **Allowed traffic** | UI on `https://<INGRESS_IP>/` (self-signed certificate; `http://` answers 301). Save a draft (proxied to the vault, 200). Show `api.github.com` allowed from the app VM. | Browser UI; `verify-traffic.sh --mode app` ALLOW rows PASS |
| 3:30–4:30 | **Partner API before/after** | `:8443` BLOCKED, then add `<MY_IP>` to `ipg-trusted-partners`, then `:8443` 200 (section 3, step 5). | Two terminal rows, time-stamped |
| 4:30–5:30 | **Blocked traffic** | DENY rows: outbound telnet / SSH / RDP (`nsg-app`), inbound `:8081` (`nsg-data`), `pastebin.com` / `httpbin.org` (firewall L7). | Table, layer column |
| 5:30–6:00 | **Sentinel trigger** | Run the `attack` probe **now** (SSH to vm-app-01). Start the stopwatch for the NRT delay. | Probe exit line; Sentinel incident pending |
| 6:00–7:00 | **Containment** | Fresh-socket save fails 503. SSH to vm-data-01: `127.0.0.1:5000/health` still 200. `IP Flow Verify` names `Deny-SOAR-Vault-CircuitBreaker`. | 503 page; flow-verify output |
| 7:00–8:00 | **Recovery** | `.\scripts\lift-quarantine.ps1` (disarms SOAR first, then removes the rule). The next fresh save returns 200. | Quarantine lifted receipt |
| 8:00–8:45 | **DDoS and cost** | Infrastructure protection active on `pip-afw-ingress`. Paid plan documented with `what-if` only. 429 is app-layer. Cost by resource group. | `docs/ddos-protection-design.md`; `check-usage.ps1` output |
| 8:45–9:30 | **IaC and teardown (Task 17)** | `deploy.ps1 -Phase core -WhatIf` output, and the ordered teardown plan. Do not run destroy in the viva. | What-if summary; teardown plan text |
| 9:30–10:00 | **Close** | Stop the stack, then the shutdown receipt. The replay snapshot is the backup if Sentinel is slow. | `stop-demo.ps1` receipt |

**Timing rule:** if the Sentinel incident has not appeared by 6:00, go straight to containment. Show the `VERIFIED_REPLAY` snapshot and label it as a dated replay. Do not wait on the pipeline.

---

## 3. Copy-paste operator commands

**Step 1 — allowed UI and SOC view.** `https://<INGRESS_IP>/` in the browser (accept the self-signed certificate warning; it comes from Key Vault). Use the operator token from your password manager for writes.

**Step 2 — firewall-side ALLOW proof from the app VM**
```bash
./scripts/verify-traffic.sh --mode app
```

**Step 3 — DENY layer details, from the laptop**
```bash
./scripts/verify-traffic.sh --mode external --ingress-ip <INGRESS_IP>
```

**Step 4 — Partner API, before the IP-group change (expect BLOCKED)**
```bash
./scripts/verify-traffic.sh --mode external --ingress-ip <INGRESS_IP> --partner-expect BLOCKED
```

**Step 5 — Partner API add-and-remove (PowerShell, uses the shared helpers)**
```powershell
. .\scripts\blogbert-common.ps1; Connect-Blogbert
$mine = Get-BlogbertPublicIp
Set-BlogbertIpGroup -Name ipg-trusted-partners -Cidrs @("$mine/32", $BlogbertSentinelCidr)   # AFTER: expect 200
# ... run the :8443 check here ...
Set-BlogbertIpGroup -Name ipg-trusted-partners -Cidrs @($BlogbertSentinelCidr)              # restore sentinel only
```
Check `:8443` after the add: `./scripts/verify-traffic.sh --mode external --ingress-ip <INGRESS_IP>`.

**Step 6 — Sentinel trigger (on vm-app-01, only while armed)**
```bash
./scripts/verify-traffic.sh --mode attack --confirm-armed
```
The probe comes from `10.11.1.4` to `10.11.2.4:5432`. It is denied at the firewall by `deny-raw-db-bypass`, which fires NRT Rule 1 and then the SOAR playbook.

**Step 7 — containment proof (fresh socket)**
```bash
curl -sk -o /dev/null -w '%{http_code}\n' -H 'Connection: close' https://<INGRESS_IP>/api/v1/vault/status   # expect 503 (quarantine)
```
On vm-data-01, confirm the vault itself is healthy: `curl -s http://127.0.0.1:5000/health` returns 200.

IP Flow Verify (Network Watcher, from any shell with Azure CLI):
```bash
az network watcher test-ip-flow --resource-group rg-blogbert-sec --vm vm-data-01 --direction Inbound \
  --protocol TCP --local 10.11.2.4:5000 --remote 10.11.1.4:50000
```
Expect `access: Deny` and `ruleName: Deny-SOAR-Vault-CircuitBreaker`.

**Step 8 — recovery**
```powershell
# Disarms la-blogbert-soar first (soarArmed=false), so a delayed run cannot re-create the rule.
.\scripts\lift-quarantine.ps1
```
Next fresh save returns 200. Confirm with the curl above (expect 200).

**Step 9 — routing proof**
```powershell
Connect-AzAccount   # if not already signed in
Get-AzEffectiveRouteTable -NetworkInterfaceName nic-app-01 -ResourceGroupName rg-blogbert-sec | Format-Table
```
Show the two UDRs (`0.0.0.0/0`, `10.11.2.0/24`) with next hop `VirtualAppliance` at the firewall address.

Next-hop proof:
```bash
az network watcher show-next-hop --resource-group rg-blogbert-sec --vm vm-app-01 --source-ip 10.11.1.4 --dest-ip 10.11.2.4
```

**Step 10 — Sentinel evidence (KQL in Log Analytics, `law-blogbert-sec`)**
```kql
AZFWNetworkRule
| where TimeGenerated > ago(2h) and Action == "Deny"
| project TimeGenerated, SourceIp, DestinationIp, DestinationPort, Rule
| order by TimeGenerated desc

AZFWApplicationRule
| where TimeGenerated > ago(2h) and Action == "Deny"
| project TimeGenerated, SourceIp, Fqdn, Rule
| order by TimeGenerated desc
```

**Step 11 — shutdown**
```powershell
.\scripts\stop-demo.ps1
```

---

## 4. Sentinel timing strategy (NRT)

- NRT rules run about every minute, with a built-in delay of about 2 minutes after ingestion. Expect an incident **3–5 minutes** after the probe.
- **Trigger early.** The probe runs at 5:30, so the incident is due around 8:30–10:30. Containment (6:00–8:00) does not depend on it. The SOAR playbook writes the circuit breaker in parallel.
- **Backup:** `export_evidence.py` writes `app/web/replay-snapshot.json` with `mode: "verified_replay"` and a `capture_utc` stamp. Pre-save it at pre-flight (step 5), and re-export after the probe. Present it as a **dated replay**, never as a live incident.
- If the incident is still missing at 9:30, say so and show the replay. Do not claim the live incident fired.

---

## 5. Evidence sheets

### 5.1 Core Task 11 — four rows (must pass)

| # | Requirement | Evidence | Pass condition |
|---|---|---|---|
| 1 | VNet, subnets, inbound and outbound NSGs | 4 subnets, 2 ASGs, zero VM public IPs. Outbound deny: `vm-app-01 → :23 / :445 / 10.11.2.4:22 / :3389` via `Deny-Unsafe-Lateral-And-Cleartext`. Inbound deny: `vm-app-01 → 10.11.2.4:8081` passes the firewall and is dropped at `nsg-data` `Deny-NSG-Inbound-Test-8081`. | `verify-traffic.sh --mode app` DENY rows PASS |
| 2 | DDoS protection and cost rationale | Infrastructure protection active on `pip-afw-ingress`. Paid plan documented with `what-if`. 429 labelled app-layer. | `docs/ddos-protection-design.md`; external burst row PASS |
| 3 | Azure Firewall and UDR routing | `afw-blogbert` (Basic). `Get-AzEffectiveRouteTable` and `show-next-hop` show `VirtualAppliance → <fw private IP>` on both VMs. | Route output shows the firewall next hop |
| 4 | Allowed vs. blocked proof | Allowed: `:443` (`:80` → 301), Partner `:8443` after the IP-group change, `:5000` vault from app, `api.github.com`. Blocked: `:5432` `deny-raw-db-bypass`, vault egress `deny-data-all-routed-egress`, `pastebin.com` `deny-exfil-fqdns`. | Timestamped `verify-traffic.sh` tables and the KQL denies |

### 5.2 Supporting sheets (Task 12, 6, 17, 18)

| Task | Evidence | Where |
|---|---|---|
| 12 — SIEM and alerting | Firewall diagnostics to `law-blogbert-sec`. NRT Rule 1 (`deny-raw-db-bypass`) and Rule 2 (`deny-exfil-fqdns`). Email alert `alert-blogbert-fw-deny`. Replay snapshot. | Sentinel incidents; `app/web/replay-snapshot.json` |
| 6 — SOAR | `la-blogbert-soar` `armed` parameter, circuit-breaker rule `Deny-SOAR-Vault-CircuitBreaker` (priority 110), containment then recovery. | Section 3, steps 6–8 |
| 17 — IaC lifecycle | `deploy.ps1 -Phase core -WhatIf`. Ordered teardown (`fl-blogbert-vnet`, then `rg-blogbert-sec`). Recreate from Bicep. | `scripts/teardown.ps1` plan; what-if output |
| 18 — Cost governance | `check-usage.ps1` month-to-date by resource group. Budgets `budget-sub-blogbert-50` and `budget-rg-blogbert-30`. Shutdown receipt. | `check-usage.ps1`; `stop-demo.ps1` |

---

## 6. Viva Q&A (tough questions)

**Why Basic and not Standard or Premium firewall?**
Cost. Basic gives the network and application rules, FQDN filtering, DNAT, and UDR routing this design needs, at a fraction of the price. It has no TLS inspection, and its IDPS runs in alert mode only. `threatIntelMode` is `Alert`, so the design does not rely on threat intel to block. Be clear: we do not claim TLS inspection or IDPS blocking.

**Is the NSG enough? Why a firewall as well?**
The NSGs are the subnet-level control and enforce on each NIC. The firewall adds FQDN-level control and a single inspection point for cross-subnet traffic. The two layers are independent: `vm-app-01` gets an NSG denial on outbound `:23` and a separate NSG denial on inbound `:8081`, each one enforced by a different rule.

**Why no public IPs on the VMs?**
Less attack surface. Only the firewall has public IPs. Admin SSH goes through DNAT on `:2222` and `:2223`, locked to a `/32` IP group.

**Is DDoS protection actually enabled?**
Azure's infrastructure protection is active on the public IP with no configuration. We did not pay for a plan, and the document shows why. The paid option is documented and validated with `what-if`, but not deployed. Our 429 check is app-layer throttling, not DDoS mitigation.

**What does a 429 prove about DDoS?**
Nothing about DDoS. It shows nginx's `limit_req` works on `/health`. Nginx sees a shared source address behind the firewall, so the limit is coarse.

**Why did you not run a DDoS simulation?**
Microsoft's simulation policy requires notification and agreed rules of engagement. This is a single-student project, so we did not run one. The burst check is labelled app-layer.

**Why does the Sentinel incident take minutes?**
NRT rules run about every minute with a built-in delay of about 2 minutes after ingestion. That is why we triggered early and kept a dated replay.

**Is the SOAR safe? Could it block production?**
It only writes one rule: `Deny-SOAR-Vault-CircuitBreaker` on `nsg-data`, priority 110, `10.11.1.4/32 → 10.11.2.4/32` on TCP 5000. It runs only while armed, and it only fires on the exact rule `deny-raw-db-bypass` from `10.11.1.4`. Recovery disarms first, then deletes only that rule, then confirms the vault path returns 200.

**What if the SOAR run is still going when you lift the quarantine?**
Disarm first, so no new run starts. The script waits for in-flight runs (default 120 s) and checks again that the rule has not come back.

**What do you pay for when the firewall is deallocated?**
Deallocating stops the firewall and VM hourly charges. Public IPs, OS disks, Log Analytics ingestion, storage, and Logic App runs still bill. The shutdown receipt says so.

**Can an operator lock themselves out during the demo?**
The admin IP group is set by `start-demo.ps1` to the presenter's `/32`. The sentinel is always kept, so the group is never empty. `lift-quarantine.ps1` disarms `la-blogbert-soar` (`armed=false`) and removes only the priority 110 circuit-breaker rule.

**Does this need AbuseIPDB?**
No. It is optional enrichment on a non-critical path. Core containment works with it disabled.

---

## 7. Known limits (say these before the evaluator asks)

- DDoS paid plan USD prices should be re-checked on Microsoft's pricing page before the viva (see `docs/ddos-protection-design.md`); on `Azure for Students`, CLI cost queries (`az consumption usage list`) can lag or return empty/429, so check live credit balance in Azure Portal → Education Hub.
- BlogBERT data is synthetic (*Mehran Metal Containers*).
- All scripts, Firewall `Throughput` metric, Sentinel NRT/SOAR containment & recovery, and `stop-demo.ps1` / `start-demo.ps1` round-trip were live-verified on `2026-12-07` UTC (see `docs/verification-evidence.md`).
