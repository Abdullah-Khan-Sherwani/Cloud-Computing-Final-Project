<#
.SYNOPSIS
    Ordered teardown for the Task 17 recreate proof. Deletes the project's flow-log child, then rg-blogbert-sec,
    purges the soft-deleted project Key Vault so a rebuild can reuse its name, and removes the
    subscription-level leftovers (activity-log diagnostic setting, BlogBERT custom roles).
.DESCRIPTION
    Without -ConfirmDestroy the script only prints the plan and exits with code 1. It does not call Azure
    at all in that mode, so nothing is deleted by accident. It never touches NetworkWatcher_eastasia,
    NetworkWatcherRG, rg-blogbert-gov or IBA1. The flow log lives in the shared watcher RG, outside
    rg-blogbert-sec, so it must be deleted first. Each step checks with a fresh read and skips what is
    already gone, so a re-run after a partial teardown finishes the job.
#>
[CmdletBinding()]
param(
    [switch]$ConfirmDestroy
)

$ErrorActionPreference = 'Stop'

$Subscription = 'Azure for Students'
$ProjectRg    = 'rg-blogbert-sec'
$WatcherRg    = 'NetworkWatcherRG'
$Watcher      = 'NetworkWatcher_eastasia'
$FlowLogName  = 'fl-blogbert-vnet'
$flowLogScope = "$WatcherRg/$Watcher/flowLogs/$FlowLogName"
$ActivityDiag = 'diag-activity-law-blogbert'

Write-Host 'TEARDOWN PLAN'
Write-Host "  1. Delete flow-log child only: $flowLogScope (if it exists)"
Write-Host "  2. Delete resource group      : $ProjectRg (az group delete --yes)"
Write-Host "  3. Purge soft-deleted vault   : kv-blogbert-* that belonged to $ProjectRg"
Write-Host "  4. Delete subscription diag   : $ActivityDiag (activity log to the deleted workspace)"
Write-Host "  5. Delete custom roles        : 'BlogBERT *' roles assignable only in $ProjectRg"
Write-Host "  Never touched                 : $WatcherRg/$Watcher, rg-blogbert-gov, IBA1"

if (-not $ConfirmDestroy) {
    Write-Warning 'Nothing deleted. Re-run with -ConfirmDestroy to execute the plan above.'
    exit 1
}

$azCmd = Get-Command az -ErrorAction SilentlyContinue
$az = if ($azCmd) { $azCmd.Source } else { Join-Path $env:USERPROFILE '.local\azure-cli\bin\az.cmd' }

& $az account set --subscription $Subscription
if ($LASTEXITCODE -ne 0) { throw "Could not select subscription '$Subscription'." }
$subId = & $az account show --query id -o tsv
$flowLogId = "/subscriptions/$subId/resourceGroups/$WatcherRg/providers/Microsoft.Network/networkWatchers/$Watcher/flowLogs/$FlowLogName"

# Step 1: flow-log child, by exact ARM id, only if it exists.
& $az resource show --ids $flowLogId -o none
if ($LASTEXITCODE -eq 0) {
    & $az resource delete --ids $flowLogId
    if ($LASTEXITCODE -ne 0) { throw "Failed to delete $flowLogScope." }
    & $az resource show --ids $flowLogId -o none
    if ($LASTEXITCODE -eq 0) { throw "$flowLogScope still exists after delete." }
    Write-Host "Step 1 done: deleted $flowLogScope."
}
else {
    Write-Host "Step 1 skipped: $flowLogScope does not exist."
}

# Step 2: project resource group. The governance RG is untouched.
if ((& $az group exists --name $ProjectRg) -eq 'true') {
    & $az group delete --name $ProjectRg --yes
    if ($LASTEXITCODE -ne 0) { throw "az group delete failed for $ProjectRg." }
    if ((& $az group exists --name $ProjectRg) -eq 'true') { throw "$ProjectRg still exists after delete." }
    Write-Host "Step 2 done: $ProjectRg deleted at $((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))."
}
else {
    Write-Host "Step 2 skipped: $ProjectRg does not exist."
}

# Step 3: the vault name is fixed per resource group, so its soft-deleted copy blocks a rebuild.
# Filtered in PowerShell: -like is case-insensitive, and ARM ids do not keep one casing.
$deleted = @((& $az keyvault list-deleted --resource-type vault -o json | ConvertFrom-Json) |
    Where-Object { $_.name -like 'kv-blogbert-*' -and $_.properties.vaultId -like "*/resourceGroups/$ProjectRg/*" })
foreach ($vault in $deleted) {
    & $az keyvault purge --name $vault.name --location $vault.properties.location
    if ($LASTEXITCODE -ne 0) { throw "Failed to purge Key Vault $($vault.name)." }
    & $az keyvault show-deleted --name $vault.name -o none
    if ($LASTEXITCODE -eq 0) { throw "Key Vault $($vault.name) is still soft-deleted after purge." }
    Write-Host "Step 3 done: purged soft-deleted Key Vault $($vault.name)."
}
if (-not $deleted) { Write-Host 'Step 3 skipped: no soft-deleted project Key Vault.' }

# Step 4: the activity-log export is subscription-scoped, so deleting the RG leaves it behind.
& $az monitor diagnostic-settings subscription show --name $ActivityDiag -o none
if ($LASTEXITCODE -eq 0) {
    & $az monitor diagnostic-settings subscription delete --name $ActivityDiag --yes
    if ($LASTEXITCODE -ne 0) { throw "Failed to delete diagnostic setting $ActivityDiag." }
    & $az monitor diagnostic-settings subscription show --name $ActivityDiag -o none
    if ($LASTEXITCODE -eq 0) { throw "Diagnostic setting $ActivityDiag still exists after delete." }
    Write-Host "Step 4 done: deleted subscription diagnostic setting $ActivityDiag."
}
else {
    Write-Host "Step 4 skipped: $ActivityDiag does not exist."
}

# Step 5: role definitions live at subscription level and outlive the RG they were scoped to.
$roleFilter = { $_.roleName -like 'BlogBERT *' -and @($_.assignableScopes).Count -eq 1 -and $_.assignableScopes[0] -like "*/resourceGroups/$ProjectRg" }
$roles = @((& $az role definition list --custom-role-only true -o json | ConvertFrom-Json) | Where-Object $roleFilter)
foreach ($role in $roles) {
    & $az rest --method delete --url "https://management.azure.com$($role.id)?api-version=2022-04-01" -o none
    if ($LASTEXITCODE -ne 0) { throw "Failed to delete custom role '$($role.roleName)'." }
    Write-Host "Step 5: deleted custom role '$($role.roleName)'."
}
if (@((& $az role definition list --custom-role-only true -o json | ConvertFrom-Json) | Where-Object $roleFilter).Count) {
    throw "BlogBERT custom roles for $ProjectRg still exist after delete."
}
if (-not $roles) { Write-Host 'Step 5 skipped: no BlogBERT custom roles.' }
