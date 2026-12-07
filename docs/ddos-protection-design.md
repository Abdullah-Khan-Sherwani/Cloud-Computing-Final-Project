# Task 11 · Azure DDoS Protection — design and cost runbook

- **Date:** 2026-12-08
- **Scope:** Task 11 instruction 2, "Enable Azure DDoS Protection on the virtual network (or document the setup if cost is a concern)."
- **Owner:** Abdullah (individual submission). Region `eastasia`. Subscription `Azure for Students`.
- **Status:** Decision made. Platform protection is active. The paid plan is documented and can be validated with `what-if`, but is **not deployed**.

> **Price check, read first.** Prices below are from the planning card and the Microsoft pricing pages. A web search on 2026-12-08 could not confirm the current USD figures. Two findings:
> - The `$2,944/month` Network Protection figure could not be confirmed. A 2021 Tech Community post uses it. The current pricing page describes a **flat monthly fee that covers 100 public IPs**, with extra IPs metered per resource. The "15-PIP break-even" in the planning card is therefore **not supported** by what I could find.
> - The `$199 per resource` IP Protection figure appears only in an example on the Microsoft Learn pricing guide. It is not labelled as monthly.
>
> Re-check both on <https://azure.microsoft.com/pricing/details/ddos-protection/> before the viva and update the table in section 3.

---

## 1. Decision

| Layer | What we do | Cost | Status |
|---|---|---|---|
| Azure **Infrastructure DDoS protection** | Relies on the platform-level protection that covers every public IP in Azure, including `pip-afw-ingress`. | $0 | **Active** (no configuration needed) |
| **IP Protection** (per public IP) | Documented. Would apply to `pip-afw-ingress` and `pip-afw-mgmt`. | Per resource (see section 3) | Not enabled |
| **Network Protection** (per VNet plan) | Documented. Bicep toggle `enablePaidDdosPlan` on `vnet-blogbert-ea`. | Plan fee (see section 3) | Not enabled. `what-if` only |

**Why not pay for a plan:** the project has about $67 of credit left and a 2-week window. Two public IPs on IP Protection at the quoted `$199` per resource would cost far more than that over the window, if the figure is monthly. Infrastructure protection is free, always on, and covers the only public entry point (the firewall ingress IP). The paid option stays documented so the evaluator can see the decision was made on cost, not oversight.

**Why the VMs need no DDoS plan:** `vm-app-01` and `vm-data-01` have **zero public IPs**. Only the firewall has public IPs, so only `pip-afw-ingress` and `pip-afw-mgmt` are in scope.

---

## 2. Infrastructure protection (active)

- Applies automatically to Azure public IPs. Volumetric and protocol attacks are absorbed at the Azure edge before they reach `afw-blogbert`.
- No setting to change. Evidence to show: the Standard static IP `pip-afw-ingress` exists and is attached to `afw-blogbert`.
- Limit: this protects against **network-layer floods** against Azure infrastructure. It does not inspect HTTP requests and does not protect the app from a high request rate. That gap is covered by the app-layer throttle in section 5.

---

## 3. Paid options (documented, not deployed)

### 3.1 Comparison

| Option | Billing model (to confirm) | Covers | Fit for this project |
|---|---|---|---|
| Infrastructure (active) | Included, $0 | Platform-level L3/L4 protection for all public IPs | **Chosen** |
| IP Protection | Per protected public IP. Quoted as **$199 per resource** in a Learn example; confirm whether monthly or prorated | Each protected PIP, with adaptive tuning and metrics | Too costly for 2 PIPs against $67 credit |
| Network Protection | Plan with a fixed fee that covers **100 public IPs**, extra IPs metered. Planning card: $2,944/mo (unverified) | All public IPs in the linked VNet, plus WAF discount where applicable | Not sensible for 2 PIPs |

### 3.2 Bicep toggle (`vnetAndFwSubnets.bicep`)

The VNet declaration owns the toggle (one VNet declaration only):

```bicep
@description('Enable the paid DDoS Network Protection plan. Off by default; documented, not deployed.')
param enablePaidDdosPlan bool = false

// api-version is illustrative: match the version bicep-infra uses for the VNet.
resource ddosPlan 'Microsoft.Network/ddosProtectionPlans@2024-05-01' = if (enablePaidDdosPlan) {
  name: 'ddos-blogbert'
  location: location
  tags: tags
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-blogbert-ea'
  // ... address space, subnets, tags unchanged ...
  properties: {
    enableDdosProtection: enablePaidDdosPlan
    ddosProtectionPlan: enablePaidDdosPlan ? { id: ddosPlan.id } : null
  }
}
```

Validate without deploying (operator only, from the repo root):

```bash
az deployment group what-if --resource-group rg-blogbert-sec \
  --template-file infra/main.bicep \
  --parameters operatorIpCidr="<your IP>/32" adminSshPublicKey="<public key>" enablePaidDdosPlan=true
```

Expected `what-if` output: `Create` for the plan and `Modify` for `vnet-blogbert-ea` (`enableDdosProtection` true). Nothing else changes. Do **not** run the create. Check that the `what-if` output shows no change to the firewall or the NSGs.

### 3.3 Portal walkthrough (IP Protection, for explanation only)

Blade names change over time. Find the same settings by searching for "DDoS" in the portal.

1. Azure portal → **Public IP addresses** → `pip-afw-ingress`.
2. Open the **DDoS protection** setting and select **IP Protection**. This is the per-IP path. Do not click Save during the viva.
3. Explain: with this set, Azure tunes mitigation per IP and the **Metrics** view shows mitigation state.

Network Protection has the same shape under **Virtual networks → vnet-blogbert-ea → DDoS protection** (plan selection). Do not change either in the demo.

---

## 4. Monitoring (what we would watch if the paid plan were on)

Metrics in Azure Monitor for the protected resource (**Metrics** blade; metric names as listed in Microsoft's DDoS Protection monitoring docs, confirm them in the portal before the viva):

| Metric | Meaning | Use in the viva |
|---|---|---|
| `IfUnderDDoSAttack` | 1 while the resource is under mitigation | Shows the alert would fire |
| `PacketsDroppedDDoS` | Packets dropped by mitigation | Shows mitigation working |
| `BytesDroppedDDoS` | Bytes dropped by mitigation | Cost/impact context |

We show these as a **documented** monitoring design. We have no live attack data, and we do not claim to have observed one.

---

## 5. Why the local 429 is not DDoS mitigation

- Nginx on `vm-app-01` rate-limits `GET /health` with `limit_req zone=health_limit burst=10 nodelay; limit_req_status 429;`. `verify-traffic.sh --mode external` sends 40 requests at concurrency 10 and expects at least one `429`.
- That is **app-layer throttling**. Nginx counts requests per `$binary_remote_addr`. Behind the firewall's DNAT and SNAT, that address is the firewall's backend address, so the bucket is shared across clients. This is a rough per-source limit, not a per-attacker limit.
- It does not stop volumetric floods, and it does not run before traffic reaches the firewall. Azure's infrastructure protection (section 2) is what handles those, upstream of our VNet.
- We run **no** DDoS simulation and claim no Azure L3/L4 mitigation test.

---

## 6. Microsoft DDoS simulation rules of engagement

- Microsoft's DDoS simulation policy requires customers to follow its simulation-testing process before any DDoS-style test against Azure-hosted endpoints. That process requires prior notification and agreed rules of engagement. Read the current policy before any test.
- This project runs **no** DDoS simulation. The 40-request burst is a bounded app-layer check against `/health` from the presenter's own client, to show throttling works. It is not a flood.
- If the evaluator asks for a DDoS test, the answer is: we did not run one, because the rules of engagement require notification and this is a single-student project. The 429 check is labelled app-layer.

---

## 7. Removal steps (if the paid plan is ever enabled)

1. Disassociate the VNet: set `enableDdosProtection: false` and remove `ddosProtectionPlan` from `vnet-blogbert-ea` (redeploy `infra/main.bicep` with `enablePaidDdosPlan=false`).
2. Disable IP Protection on `pip-afw-ingress` / `pip-afw-mgmt` (portal: **DDoS protection → Disable**).
3. Delete the plan `ddos-blogbert` if it is no longer needed.
4. Confirm in Cost Management that the plan's line item has stopped. Billing can lag, so check the next day.

For this project the default is Infrastructure protection only, and steps 1–4 are not needed.

---

## 8. Evidence for the evaluator

- This document (decision, cost rationale, `what-if` plan).
- `Public IP addresses → pip-afw-ingress → DDoS protection` in the portal, showing the platform-default setting.
- `verify-traffic.sh --mode external` output, with the `429` row labelled as app-layer throttling.
- Cost receipt from `check-usage.ps1`, showing the spend is inside budget.
