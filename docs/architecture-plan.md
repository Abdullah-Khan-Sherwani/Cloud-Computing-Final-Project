# Locked Master Architecture Plan — BlogBERT Cloud Security Edition (Task 11)

> **Status:** **Implemented and verified** (`docs/verification-evidence.md`). Issue #1 enhancements (`docs/backlog-issue-1-plan.md`) add rule IP Groups, Key Vault secrets, TLS on `:443`, scripted app install, guardrail policies, Sentinel connectors and a nightly auto-stop.  
> **Assigned Core Task:** **Task 11 — Network Security: VNet, DDoS Protection and Firewall** *(Official PDF p. 4)*  
> **Submission Mode:** Individual Student (`size = 1`, IBA `khi.iba.edu.pk` **Azure for Students**, `Owner`, `East Asia`, verified `$66.70` balance on 2026-12-07, 12-month free services active until `06/17/2027`, existing `IBA1` RG left untouched).  
> **Multi-Agent Validation:** Drafted via Hannibal's Army (`Gemini 4 Neon High` + `Gemini 4 Carbon High`), audited by Hannibal & `GPT-6.2-Astra (Medium)`, and blind-judged twice by `GPT-6.1-Terra (High)` + `GPT-6.2-Sol (Medium)` — all required minor fixes applied below.  
> **Projected Live Grade Potential (per blind judges, contingent on live execution):** **19–20 / 20** (core + presentation) | **33–34 / 35** (with complete linked depth).

---

## 1. Executive Summary & Industrial Story: `BlogBERT Cloud Security Edition`

### 1.1 Lean Azure-Only Port of a Real Startup Product
Instead of a synthetic toy form, this project protects a **lean, Azure-only port of the student's real startup product — `BlogBERT` (by Inferya)**, an AI-assisted B2B SEO content pipeline for industrial manufacturers (modeled on synthetic B2B merchant data inspired by *Mehran Metal Containers*).

- **What Is Ported:** BlogBERT's real visual brand identity (`blogbert-mark.webp`, `inferya-mark.png`) and human-gated editorial flow (*Topic Queue → Keyword Brief → Draft Review → Operator Approve/Save*), backed by a private **Content Queue & Synthetic Merchant-Token Vault** (`vm-data-01:5000`, SQLite).
- **What Is Deliberately Excluded (Zero Bloat / Zero Production Risk):** No 4 GB `open-seo` container, no SearXNG, no local Docker Compose/Supabase/Keycloak/Google OAuth raw-IP conflicts, no `llama-index`/`litellm`, no paid LLM or publishing calls (`BLOGBERT_PAID_PRODUCT_ENABLED=0`, `BLOGBERT_PUBLISH_ENABLED=0`, `BLOGBERT_ENV=azure-demo`), and **zero** real client/production data.
- **Business Security Problem Solved Directly by Task 11 + Tasks 12 & 6:**
  1. **SSRF / Prompt-Injection Egress Exfiltration (`MITRE T1041`):** Blocked by Azure Firewall L7 FQDN rules (`deny-exfil-fqdns`) → `AZFWApplicationRule` → Sentinel NRT Rule 2 alert.
  2. **East-West Lateral Movement into Private Content & Merchant-Token Vault (`MITRE T1210` / `T1021`):** Blocked by zero-public-IP VMs, ASGs, Zero-Trust `4096` Deny-All NSGs (proving **both** independent outbound AND independent inbound NSG denies), and symmetric Firewall L4 inspection (`deny-raw-db-bypass`) → Sentinel NRT Rule 1 → guarded Logic App SOAR injecting **`nsg-data` Priority `110` Vault Circuit-Breaker**!
  3. **Volumetric & Endpoint Floods:** Mitigated at L3/L4 by always-on Azure Infrastructure DDoS (+ documented/Bicep paid DDoS setup) and demonstrated at app layer by Nginx **`limit_req_status 429`** on read-only `GET /health`.

### 1.2 Access Control & Public-Surface Boundaries (Judge Fix #2)
- **Public Read-Only vs. Authenticated Writes:** Publicly reachable views show read-only synthetic workspace previews. **Editorial write routes (`POST /api/v1/approve`, `POST /api/v1/topics`) are enforced server-side** with authenticated operator authorization (Bearer/operator token via Nginx/app middleware, never relying on a hidden UI button!) and scoped to the presenter/evaluator IP group.
- **Sanitized SOC Evidence Tab:** View B (`Network Defense & SOC Evidence`) is strictly read-only (`vm-app-01` Managed Identity holds only `Log Analytics Reader` + `Reader`), protected/sanitized so raw external operator IPs are masked in public views and `VERIFIED_REPLAY` snapshots.
- **Precise Scope Claims:** We describe our controls accurately as **controlled cross-subnet routing and blocked new routed data-tier egress** (acknowledging Azure platform DNS `168.63.129.16` and same-subnet traffic follow Azure platform paths), and label **AbuseIPDB** clearly as an **optional external threat-intel enrichment** (core Task 11 + Task 12 + Task 6 containment operates 100% Azure-only even with AbuseIPDB disabled!).

---

## 2. Verified Live Azure State & Step 0 Admission Gate

### 2.1 Observed Azure Portal State (2026-12-06)
- **Subscription:** `Azure for Students` (`Owner`, `Active`, `East Asia`).
- **Verified Remaining Balance (Education Hub):** **`$67.76` (`$68 out of $100`)**, **193 days left**, expires **`06/17/2027`**.
- **Active 12-Month Free Services (Unused):** **2× Free 64 GiB Premium SSD (P6) OS disks** (`0 / 2.2` used) + **750 free hrs/mo** `Standard_B2ats_v2` and `Standard_B1s` Linux compute pools.
- **Existing `IBA1` RG (`eastasia`, Left Untouched):** Stopped Windows Server 2022 VM (`Standard_B2ls_v2`) incurred **`$5.11` in Dec 1–6** (`~$0.85/day` passive disk + PIP bleed).
- **Existing Shared Watcher:** `NetworkWatcherRG/NetworkWatcher_eastasia` (referenced via nested `NetworkWatcherRG` Bicep scope; never recreated or deleted).

### 2.2 Mandatory Step 0 Admission Gate — VERIFIED LIVE (2026-12-07)
1. **Live Credit Confirmed:** **`$66.70`** remaining out of `$100` (Dec 1–7 `IBA1` spend `$6.17`, free services active until `06/17/2027`).
2. **Live `eastasia` Quotas & SKU Admission Verified (`Get-AzComputeResourceSku` + `Get-AzVMUsage` + `Get-AzNetworkUsage`):**
   - `Standard_B1s` is **`NotAvailableForSubscription`** in both `eastasia` and `southeastasia`.
   - **`Standard_B2ats_v2`** (2 vCPU, 1 GiB RAM, `PremiumIO: True`, **750 free hrs/mo**) is **100% UNRESTRICTED in `eastasia`!**
   - `eastasia` vCPU quota: **`2 / 6` used** (`4` vCPUs free) → fits **`2 × Standard_B2ats_v2` (4 vCPUs) + `2 × Free 64 GiB P6 SSDs`** = **`$0.00` compute + `$0.00` disks**!
   - `eastasia` Standard Public IPv4 quota: **`1 / 3` used** (`IBA1-ip`) → **`2` free PIPs** (exact match for Azure Firewall Basic's `pip-afw-ingress` + `pip-afw-mgmt`!).
   - `NetworkWatcherRG/NetworkWatcher_eastasia`: Verified `Succeeded` & accessible.
3. **2-VM Quota Adaptation (Zero Loss in Task 11 / 12 / 6 Coverage):** Dropped `vm-jump-01` to stay cleanly inside `eastasia`'s 4 remaining free vCPUs (`$0.00` compute & `$0.00` OS disks). Operator SSH reaches `vm-app-01` (`:2222`) and `vm-data-01` (`:2223`) directly via Firewall DNAT locked to auto-synced `/32` `ipg-admin-ips` during active sessions, while `vm-app-01` remains blocked at `nsg-app` Priority `400` from SSHing `vm-data-01`! Add a `1 GiB` swap file on `vm-app-01`'s free 64 GiB P6 SSD to prevent 1 GiB RAM OOM during `cloud-init`.

---

## 3. Pillar 0 — Core Task 11 Network Security Architecture (100% Complete)

### 3.1 Single Clean VNet, Single-SKU Firewall `Basic`, ASGs & Intentional Deferrals
- **Resource Group:** `rg-blogbert-sec` (`eastasia`), tagged `{ project: "blogbert-task11", owner: "abdullah", environment: "azure-demo" }`.
- **VNet:** `vnet-blogbert-ea` (`10.11.0.0/16`) — **4 subnets**:
  - `AzureFirewallSubnet` (`10.11.0.0/26`, no NSG/UDR) → `afw-blogbert` (**`Basic` SKU locked**, `$0.395/hr`, `pip-afw-ingress`)
  - `AzureFirewallManagementSubnet` (`10.11.0.64/26`, no NSG/UDR) → Basic mgmt NIC (`pip-afw-mgmt`)
  - `snet-app` (`10.11.1.0/24`, `nsg-app`, `rt-app`) → `vm-app-01` (`10.11.1.4`, `Standard_B2ats_v2`, 64 GiB Free P6 SSD, **0 Public IPs**, `asg-blogbert-web`)
  - `snet-data` (`10.11.2.0/24`, `nsg-data`, `rt-data`) → `vm-data-01` (`10.11.2.4`, `Standard_B2ats_v2`, 64 GiB Free P6 SSD, **0 Public IPs**, `asg-blogbert-vault`)
- **Supporting Resources:** `stblogbert<unique>` (Standard LRS, raw VNet Flow Log sink), `law-blogbert-sec` (Log Analytics + Sentinel), `kv-blogbert-<unique>` (RBAC; operator token, self-signed TLS certificate, optional AbuseIPDB key; data plane open only to the firewall egress IP and the operator IP).
- **Intentionally Deferred Off Critical Path:** Hub-and-Spoke VNet peering (extra transfer fees & routing complexity), VNet Service Endpoints (override `0.0.0.0/0` UDRs and bypass Azure Firewall!), and Defender Paid JIT (requires paid Servers Plan 2).

### 3.2 Zero-Trust Single-Protocol ASG + NSG Rules (Independent Outbound AND Inbound Denies!)
> Strictly **1 protocol per rule** and **max 1 ASG per source/destination field**. Catch-all `4096` Deny-All Inbound & Outbound on every workload NSG.

- **`nsg-app` (`snet-app`):**
  - **In:** `200` `Allow-AzFw-DNAT-To-Web` (`10.11.0.0/26 -> asg-blogbert-web`, `TCP 8080, 8443`) | `210` `Allow-AzFw-Operator-SSH` (`10.11.0.0/26 -> asg-blogbert-web`, `TCP 22`) | `4096` `Deny-All-Inbound`
  - **Out:** `200` `Allow-Web-To-Vault-Inspected` (`asg-blogbert-web -> asg-blogbert-vault`, `TCP 5000, 5432, 8081`) | `210` `Allow-Web-Egress-Via-Fw` (`asg-blogbert-web -> Internet`, `TCP 80, 443`) | `400` **`Deny-Unsafe-Lateral-And-Cleartext`** (`asg-blogbert-web -> *`, `TCP 21, 22, 23, 445, 3389` — **Independent Outbound NSG Deny!**) | `4096` `Deny-All-Outbound`
- **`nsg-data` (`snet-data`):**
  - **In:** `110` *(Dynamic SOAR target)* **`Deny-SOAR-Vault-CircuitBreaker`** (`10.11.1.4/32 -> 10.11.2.4/32`, `TCP 5000`) | `200` `Allow-Web-To-Vault` (`asg-blogbert-web -> asg-blogbert-vault`, `TCP 5000`) | `210` `Allow-AzFw-Operator-SSH` (`10.11.0.0/26 -> asg-blogbert-vault`, `TCP 22`) | `400` **`Deny-NSG-Inbound-Test-8081`** (`asg-blogbert-web -> asg-blogbert-vault`, `TCP 8081` — **Independent Inbound NSG Deny!**) | `410` `Deny-RawDB-Inbound` (`10.11.1.0/24 -> 10.11.2.0/24`, `TCP 5432`) | `4096` `Deny-All-Inbound`
  - **Out:** `200` `Allow-Vault-Egress-To-Fw-Trap` (`asg-blogbert-vault -> Internet`, `TCP 80, 443`) | `400` `Deny-Vault-Unsafe-Outbound` (`asg-blogbert-vault -> *`, `TCP 21, 22, 23, 445, 3389`) | `4096` `Deny-All-Outbound`

### 3.3 Full-Mesh Symmetric UDRs & Firewall Basic Policy (`afwp-blogbert`)
- **4 Symmetric UDRs (`disableBgpRoutePropagation: true`):** `rt-app` routes `0.0.0.0/0` & `10.11.2.0/24` → `<fwPrivateIp>`, and `rt-data` routes `0.0.0.0/0` & `10.11.1.0/24` → `<fwPrivateIp>` (`VirtualAppliance`).
- **DNAT Rules (`rcg-dnat`, Pri `100` — Judge Fix #1: NO Wildcard `*` DNAT Source!):**
  - `dnat-blogbert-ui`: **`ipg-demo-clients`** *(scoped to presenter/evaluator IPs + `198.51.100.254/32` sentinel — eliminates Microsoft's wildcard-DNAT implicit VNet SNAT quirk so `vm-data-01` preserves exact source `10.11.1.4`!)* `-> <pip-afw-ingress>:80` → `10.11.1.4:8080` (redirects to https); `dnat-blogbert-ui-https`: same source `-> :443` → `10.11.1.4:443`
  - `dnat-partner-api`: **`ipg-trusted-partners`** *(before/after IP Group test)* `-> <pip-afw-ingress>:8443` → `10.11.1.4:8443` (HTTP Partner API)
  - `dnat-app-ssh`: **`ipg-admin-ips`** *(auto-synced `/32` only during active sessions)* `-> <pip-afw-ingress>:2222` → `10.11.1.4:22`
  - `dnat-data-ssh`: **`ipg-admin-ips`** *(auto-synced `/32` only during active sessions)* `-> <pip-afw-ingress>:2223` → `10.11.2.4:22`
- **Rule sources/destinations** below are written as addresses; each deployed rule references the IP Group holding exactly that address (plus the sentinel): `10.11.1.0/24` = `ipg-app-subnet`, `10.11.2.0/24` = `ipg-data-subnet`, `10.11.0.0/16` = `ipg-vnet`, `10.11.1.4` = `ipg-vm-app-01`, `10.11.2.4` = `ipg-vm-data-01`.
- **Network Rules (`rcg-network`, Pri `200`):**
  - `rc-net-deny` (`210`): `deny-raw-db-bypass` (`10.11.1.0/24 -> 10.11.2.4:5432`), `deny-data-all-routed-egress` (`10.11.2.0/24 -> *`), `deny-insecure-protos` (`10.11.0.0/16 -> :21,:23,:445,:3389`).
  - `rc-net-allow` (`220`): `allow-web-to-vault` (`10.11.1.4 -> 10.11.2.4:5000`), **`allow-nsg-inbound-probe`** (`10.11.1.4 -> 10.11.2.4:8081` — proves `nsg-data` Inbound `400` drops `:8081` independently of Firewall!).
- **Application Rules (`rcg-app`, Pri `300`):**
  - `rc-app-deny` (`300`): `deny-exfil-fqdns` (`10.11.1.0/24 -> pastebin.com, httpbin.org, example.com` HTTP/HTTPS).
  - `rc-app-allow` (`310`): `allow-ubuntu-apt` (`10.11.1.0/24 -> *.ubuntu.com, security.ubuntu.com, azure.archive.ubuntu.com` HTTP `:80` + HTTPS `:443`) + `allow-approved-https` (`10.11.1.0/24 -> api.github.com, login.microsoftonline.com, management.azure.com, api.loganalytics.azure.com, pypi.org, files.pythonhosted.org` HTTPS `:443`) + `allow-key-vault` (`10.11.1.0/24 -> <vault>.vault.azure.net` HTTPS `:443`).

### 3.4 Azure DDoS Protection (Task 11 #2)
- Active free **Azure Infrastructure DDoS** on `pip-afw-ingress` + dated **`docs/ddos-protection-design.md`** (Infrastructure vs. IP `$199/mo` vs. Network `$2,944/mo` with 15-PIP crossover, portal setup, metrics, removal, Azure DDoS Simulation ROE) + `enablePaidDdosPlan` property owned directly inside **`vnetAndFwSubnets.bicep`** (no duplicate VNet declaration — Judge Fix #4!).
- Local **shared demo throttle** (`limit_req_status 429` on read-only `GET /health` via Nginx, acknowledging `$binary_remote_addr` reflects Firewall SNAT backend IP) — strictly labeled as app-layer throttling, NOT Azure L3/L4 DDoS mitigation.

### 3.5 Core Task 11 Evaluator Evidence Sheet (4 Rows)
1. **VNet + Subnets + Inbound/Outbound NSGs:** 4 subnets, 2 ASGs, zero VM Public IPs; **Outbound NSG Deny** (`vm-app-01 -> :23/:445` & `10.11.2.4:22/:3389` via `IP Flow Verify` naming `Deny-Unsafe-Lateral-And-Cleartext`) + **Inbound NSG Deny** (`vm-app-01 -> 10.11.2.4:8081` passing Firewall `allow-nsg-inbound-probe`, dropped at `nsg-data` `Deny-NSG-Inbound-Test-8081` while SSH on `vm-data-01` confirms local `127.0.0.1:8081/probe = 200 OK`).
2. **DDoS Setup / Cost Rationale:** Portal PIP baseline + dated `docs/ddos-protection-design.md` + `what-if` toggle + labeled `hey -n 40 -c 10 https://<pip-afw-ingress>/health` (`200`/`429`; https because `:80` only returns `301`, and hey skips certificate checks for the self-signed cert).
3. **Firewall & UDR Routing:** `afw-blogbert` (`Basic`) + `Get-AzEffectiveRouteTable` + Network Watcher **`Next Hop`** (`VirtualAppliance -> <fwPrivateIp>`) on **both** `vm-app-01` and `vm-data-01`.
4. **Allowed vs. Blocked Proof:** Timestamped paired controls (`:80`, Partner `:8443` before/after IPG change, `:5000` BlogBERT save, `api.github.com`) vs. denies (`:5432` `deny-raw-db-bypass`, Vault egress `deny-data-all-routed-egress`, `pastebin.com` `deny-exfil-fqdns`) with exact `AZFW*` KQL rows!

---

## 4. Pillar 1 — Complete Task 12 (SIEM) + Task 6 (Guarded Logic App SOAR)

- **Task 12.1 — Defender for Cloud:** Foundational CSPM enabled early (free; all paid plans OFF); Secure Score & recommendations captured.
- **Task 12.2 — Azure Monitor Logs & Email Alert:** Firewall Resource-Specific diagnostics (`AZFWNetworkRule`, `AZFWApplicationRule`, `AZFWNatRule`) + raw **VNet Flow Logs** (`stblogbert<unique>`, 5 GB/mo free, Traffic Analytics OFF) + Scheduled Query Email Alert (`alert-blogbert-fw-deny`, deployed **after** first `AZFW*` rows materialize so tables exist — Judge Fix #4!).
- **Task 12.3 — Microsoft Sentinel:** Enabled on `law-blogbert-sec` with Azure Firewall & Activity connectors.
- **Task 12.4 — Exact-Rule Sentinel NRT Analytics Rules:**
  - **NRT Rule 1 (Actionable, `High`, `T1210`):**
    ```kusto
    AZFWNetworkRule
    | where Action == "Deny"
      and Rule == "deny-raw-db-bypass"
      and SourceIp == "10.11.1.4"
      and DestinationIp == "10.11.2.4"
      and DestinationPort == 5432
    | project TimeGenerated, SourceIp, DestinationIp, DestinationPort, Protocol, Rule, Policy
    ```
    *(Entity mapping: `IP.Address <- SourceIp`. Note: NRT runs every 1 min with a built-in 2-min delay anchored to ingestion — expect **~3–5 min** end-to-end; trigger early in viva and keep a dated complete replay ready!)*
  - **NRT Rule 2 (Alert-Only, `Medium`, `T1041`):**
    ```kusto
    AZFWApplicationRule
    | where Action == "Deny" and Rule == "deny-exfil-fqdns"
    | project TimeGenerated, SourceIp, Fqdn, Protocol, Rule, Policy
    ```
- **Task 6 — Guarded Logic App SOAR (`la-blogbert-soar`, Judge Fixes #2 & #5):**
  - **Dual-Identity Auth:** Managed-identity Microsoft Sentinel API connection deployed & authorized before enabling Automation Rule; Sentinel Service Identity gets **`Microsoft Sentinel Automation Contributor`** on `rg-blogbert-sec`; Playbook Managed Identity gets `Microsoft Sentinel Responder` + resource-scoped rule write **ONLY on `nsg-data`** + optional single-secret `Key Vault Secrets User`.
  - **Controlled Trigger Path (Judge Fix #2):** Operator SSHs directly to `vm-app-01` via Firewall DNAT `:2222` (locked to `ipg-admin-ips` `/32`) and runs the controlled `:5432` probe directly on `vm-app-01` so the packet genuinely originates from `10.11.1.4`!
  - **Guarded Playbook Flow:** (1) Armed check + exact NRT Rule 1 ID + `SourceIp == "10.11.1.4"`; (2) Write **`nsg-data` Priority `110` (`Deny-SOAR-Vault-CircuitBreaker`)** (`10.11.1.4/32 -> 10.11.2.4/32 TCP 5000 Deny`) with explicit failure reporting on ARM/timeout errors; (3) Optional external **AbuseIPDB** enrichment on an illustrative public canary IOC (key in Key Vault, `Secure Inputs/Outputs` ON, running off the containment critical path so core containment works with it disabled!); (4) Post UTC audit comment to Sentinel Incident.
  - **Fresh-Connection Containment & Ordered Recovery:** Fresh non-pooled BlogBERT save fails cleanly while SSH on `vm-data-01` confirms `:5000` is healthy + `IP Flow Verify` names `Deny-SOAR-Vault-CircuitBreaker`. For recovery: **disarm exercise FIRST**, then run `scripts/lift-quarantine.ps1` (deleting ONLY `nsg-data` Pri `110`) so no delayed/concurrent run can recreate the rule, then confirm next fresh save returns `200 OK`!

---

## 5. Pillar 2 — Adapted Task 17 (Bicep IaC) + Complete Task 18 (Cost Governance)

### 5.1 Single-Owner Scoped Bicep Architecture (Judge Fixes #1 & #4)
- **Honest Framing:** Our Bicep lifecycle demonstrates full IaC mastery (deploy, 1-setting `what-if` update, destroy & recreate) on our actual Task 11 architecture (**adapted Task 17 IaC** — noting PDF Task 17 literally specifies an F1 App Service plan/web app; we can optionally add a tiny `$0` F1 sample if desired, without falsely claiming literal Task 17 otherwise).
- **Clean Scoped Modules (`infra/`):**
  1. `infra/governance-shared.bicep` (Subscription + durable `rg-blogbert-gov` scope): Email-only Action Group `ag-blogbert-budget-email` + Subscription `$50` budget (`30/50/60/80/100%`) so rebuilding `rg-blogbert-sec` never breaks subscription budget dependencies!
  2. `infra/main.bicep` (`rg-blogbert-sec` scope):
     - `vnetAndFwSubnets.bicep` (VNet + optional `enablePaidDdosPlan` property owned here + FW subnets + ASGs + NSGs)
     - `firewallAndLogs.bicep` (`afwp-blogbert`, IPGs, PIPs, `afw-blogbert` `Basic`, `law-blogbert-sec`, Diagnostic Settings)
     - `routesAndWorkloadSubnets.bicep` (4 UDRs + single-owner creation of `snet-app`/`snet-data` serialized)
     - `compute.bicep` (NICs + 2 VMs `Standard_B2ats_v2` with pinned Ubuntu 24.04 x64, 2× Free P6 64 GiB disks, and 1 GiB swap file on `vm-app-01`)
     - Nested `flowLogs.bicep` scoped explicitly to **`NetworkWatcherRG`** referencing `existing NetworkWatcher_eastasia`!
     - `siemSoar.bicep` (deployed *after* Phase 1 generates first `AZFW*` rows so tables exist: Sentinel, 2 NRT rules, Monitor Log Alert, `la-blogbert-soar` + Managed-Identity Sentinel API connection, optional `kv-blogbert`)
  3. `infra/rg-governance.bicep` (`rg-blogbert-sec` scope, deployed *after* initial Firewall Policy or with tested `Microsoft.Network/firewallPolicies` exemption if ARM tagging limitation triggers — Judge Fix #2 from Terra!): RG `$30` budget (`50/80/100%`) + built-in ***"Require a tag on resources" (`project`)*** Azure Policy + live `RequestDisallowedByPolicy` untagged-NSG proof + post-policy tagged deployment verification!
  - *(Serialize any tag redeploy/rebuild while SOAR is disarmed so parent NSG deploys never race a live child rule!)*

### 5.2 Complete Task 18 Cost Governance & Verified `$66.70` Budget Allowance
- **Planning Allowance (10–14 Days, ~15–20 Active Firewall Hours):**
  - Listed retail components (`Basic` FW `$6.06–$8.03`, 2 PIPs `$2.40–$3.36`, **2× Free P6 SSDs `$0`, 2× Free `Standard_B2ats_v2` Linux VMs `$0`**, raw Flow Logs `$0.05`, Logic App/Alert `$0.50–$1.50`): **`$9.01–$12.94`** with Sentinel Trial (`$10–$16` planning allowance with reserve) or **`$12.58–$23.64`** simplified Sentinel PAYG (`$15–$25` planning allowance).
  - Separate untouched `IBA1` passive bleed (`~$0.85/day`): `~$8.50–$12` over 10–14 days → combined high-end allowance `~$37` fits cleanly inside verified **`$66.70`** balance (`~$29+` safety cushion!).
  - **Hard Manual Stop Rule:** Always run `scripts/stop-demo.ps1` after every session using Microsoft-documented **`Az.Network` `Deallocate()` / `Allocate($vnet, $pipIngress, $pipMgmt)` + `Set-AzFirewall`**, followed by a fresh **`Get-AzFirewall` read-back check** confirming `0` IP configs + both VMs `Deallocated` (one forgotten week = `+$66.36`!).

---

## 6. Phased Execution Gates (Ready When You Say "Start Phase 0")

1. **Phase 0 (Admission & Durable Governance):** Fresh credit check, `az vm list-skus` (`B2ats_v2`/`B1s` + `PremiumIO` + P6 check), deploy `governance-shared.bicep` (`$50` sub budget + email Action Group), enable Defender Foundational CSPM (free, paid OFF).
2. **Phase 1 (Core Task 11 + Lean BlogBERT):** Deploy `main.bicep` (Stages 1–4 + Flow Logs), verify 1 GiB VM memory/no-OOM, verify no-internet `vm-data-01` boot, generate first `AZFW*` rows, pass all **4 Core Task 11 Evidence Rows** (including `TCP 8081` Inbound NSG deny & `nsg-app` Outbound NSG deny!).
3. **Phase 2 (Task 12 SIEM + Task 6 SOAR):** Deploy `siemSoar.bicep`, verify Sentinel NRT rules, run core-only disarmed rehearsal, run armed fresh-socket containment on `vm-app-01` → `IP Flow Verify` → disarm & `lift-quarantine.ps1` → recovery, capture dated `VERIFIED_REPLAY`.
4. **Phase 3 (Adapted Task 17 IaC + Task 18 Policy/Cost):** Deploy `rg-governance.bicep` (test Firewall Policy compatibility + untagged NSG `RequestDisallowedByPolicy` proof + post-policy tagged deploy), run surgical tag `what-if` update, run full ordered destroy & recreate (`fl-blogbert-vnet` child first!), verify `stop-demo.ps1` / `start-demo.ps1` read-back & 9-route sync, review Cost Analysis & Advisor.
5. **Phase 4 (Viva Rehearsal):** Two timed 10-minute rehearsals; keep Firewall deallocated until 30 minutes before evaluation.
