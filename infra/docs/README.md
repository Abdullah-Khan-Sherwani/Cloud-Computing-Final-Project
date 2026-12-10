# Infrastructure

```text
governance-shared.bicep (subscription)  rg-blogbert-gov, budget action group, $50 budget
main.bicep (rg-blogbert-sec)
  network   modules/vnetAndFwSubnets.bicep          VNet, firewall subnets, ASGs, NSGs
  firewall  modules/firewallAndLogs.bicep           policy, IP Groups, PIPs, firewall, Log Analytics
  routes    modules/routesAndWorkloadSubnets.bicep  UDRs, snet-app, snet-data
  compute   modules/compute.bicep                   NICs, VMs
  access    modules/appVmAccess.bicep               vm-app-01 read-only RBAC
  key-vault modules/keyVault.bicep                  vault for the operator token and TLS cert
  storage + modules/flowLogs.bicep (NetworkWatcherRG)
siem-soar.bicep (rg-blogbert-sec)       Sentinel, NRT rules, email alert, SOAR (+ playbookAccess.bicep)
rg-governance.bicep (rg-blogbert-sec)   $30 budget, require-`project`-tag policy, guardrail policies
app.bicep (rg-blogbert-sec)             run commands that install app/ on both VMs
auto-stop.bicep (rg-blogbert-sec)       nightly 02:00 PKT stop Logic App (+ autoStopAccess.bicep: stop-only role)
```

Role assignment names are `guid(scope, principalId, role)`, so a recreated identity gets a fresh
assignment. The `*Access.bicep` modules exist because a resource's principal ID is only known at
runtime and a module parameter is the way to use it in a name.

## Deploy order

Run from the repository root.

```powershell
# Alert recipients (governance and siem) are never committed: set BLOGBERT_ALERT_EMAILS, or put
# BLOGBERT_ALERT_EMAILS=a@example.com,b@example.com in the git-ignored .env (scripts/deploy.ps1 reads it).

# Phase 0
az deployment sub create -l eastasia -f infra/governance-shared.bicep -p alertEmails='["a@example.com"]'

# Phase 1
$env:BLOGBERT_OPERATOR_IP_CIDR = '<your public IP>/32'
$env:BLOGBERT_SSH_PUBLIC_KEY = Get-Content <path to ed25519 .pub>
az group create -n rg-blogbert-sec -l eastasia --tags project=blogbert-task11 owner=abdullah environment=azure-demo
az deployment group create -g rg-blogbert-sec -p infra/main.bicepparam

# Phase 2, after firewall traffic shows up in AZFWNetworkRule and AZFWApplicationRule
$sp = az ad sp show --id 98785600-1bb7-4fb9-b9fa-19afe2c8a360 --query id -o tsv
az deployment group create -g rg-blogbert-sec -f infra/siem-soar.bicep -p sentinelServicePrincipalObjectId=$sp alertEmails='["a@example.com"]'

# Phase 3
az deployment group create -g rg-blogbert-sec -f infra/rg-governance.bicep

# App, with the VMs running and the vault secrets set (scripts/set-vault-secrets.ps1).
# scripts/deploy.ps1 -Phase app passes the committed app/ folder as appArchive.
.\scripts\deploy.ps1 -Phase app

# Auto-stop (any time after Phase 1)
az deployment group create -g rg-blogbert-sec -f infra/auto-stop.bicep
```

`main.bicep -p deploySiemSoar=true` does Phase 2 as part of the main deployment. Phase 2 always needs
`alertEmails` (at least one address): `scripts/deploy.ps1 -Phase siem` passes it from
`BLOGBERT_ALERT_EMAILS` in the environment or the git-ignored `.env`; by hand, pass it as above.

## Operating notes

- **Arm / disarm SOAR:** redeploy `siem-soar.bicep` with `soarArmed=true` / `false` (default).
  Disarm before lifting the quarantine.
- **Redeploying `main.bicep`** rewrites the NSGs (removes the priority 110 quarantine rule) and the
  IP Groups (back to the seeded addresses). Disarm SOAR first.
- **A deallocated firewall** must be started before redeploying `main.bicep`; the deployment
  declares its IP configurations and billing resumes.
- **No `AZFW*` tables yet** makes the NRT rules and the alert fail validation. Generate traffic first.
- **Empty `sentinelServicePrincipalObjectId`** skips the Automation Rule (`automationRuleDeployed`
  output is `false`), so the playbook never runs by itself.
- **Key Vault** (`kv-blogbert-<suffix>`, RBAC mode, purge protection off): the core phase gives the
  deployer `Key Vault Secrets Officer` and `Certificates Officer` and vm-app-01 `Key Vault Secrets
  User`. `scripts/set-vault-secrets.ps1` stores the token and creates the certificate.
- **AbuseIPDB (off by default; unsupported with the hardened vault):** add the secret
  `abuseipdb-api-key` to the project Key Vault first, then deploy with `enableAbuseIpdbEnrichment=true`.
  The read role in `modules/playbookAccess.bicep` is scoped to that existing secret, so the deploy
  fails without it. Even then, the vault's `defaultAction: Deny` would likely refuse the playbook's
  `Get_AbuseIPDB_key` call with 403: Logic Apps outbound IPs are not in `ipRules`, and Logic Apps is
  not a trusted service for the `AzureServices` bypass. Making it work needs the region's Logic Apps
  outbound IP ranges in `ipRules` (shared, wide), or a Standard Logic App with VNet integration and a
  private endpoint on the vault.
- **Teardown:** delete `fl-blogbert-vnet` in `NetworkWatcherRG` first, then `rg-blogbert-sec`, then
  purge the soft-deleted Key Vault (same name on rebuild). `scripts/teardown.ps1` does all three,
  then removes the subscription-level leftovers (activity-log diagnostic setting, BlogBERT custom roles).
- **Auto-stop:** `la-blogbert-autostop` deallocates `afw-blogbert` and both VMs every night at
  02:00 Asia/Karachi, over REST, with a custom role limited to that. Azure for Students cannot create
  an Automation account in any region it allows, so this is a Logic App, not a runbook.
- **Paid DDoS** (`enablePaidDdosPlan=true`) costs about $2,944 a month. Use `what-if` only.
