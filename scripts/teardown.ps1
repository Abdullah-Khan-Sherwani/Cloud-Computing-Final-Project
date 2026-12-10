<#
.SYNOPSIS
    Ordered teardown for the Task 17 recreate proof. Deletes the project's flow-log child, then rg-blogbert-sec,
    then purges the soft-deleted project Key Vault so a rebuild can reuse its name.
.DESCRIPTION
    Without -ConfirmDestroy the script only prints the plan and exits with code 1. It does not call Azure
    at all in that mode, so nothing is deleted by accident. It never touches NetworkWatcher_eastasia,
    NetworkWatcherRG, rg-blogbert-gov or IBA1. The flow log lives in the shared watcher RG, outside
    rg-blogbert-sec, so it must be deleted first.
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

Write-Host 'TEARDOWN PLAN'
Write-Host "  1. Delete flow-log child only: $flowLogScope (if it exists)"
Write-Host "  2. Delete resource group      : $ProjectRg (az group delete --yes)"
Write-Host "  3. Purge soft-deleted vault   : kv-blogbert-* that belonged to $ProjectRg"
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
& $az group delete --name $ProjectRg --yes
if ($LASTEXITCODE -ne 0) { throw "az group delete failed for $ProjectRg." }
if ((& $az group exists --name $ProjectRg) -eq 'true') { throw "$ProjectRg still exists after delete." }
Write-Host "Step 2 done: $ProjectRg deleted at $((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))."

# Step 3: the vault name is fixed per resource group, so its soft-deleted copy blocks a rebuild.
$deleted = @(& $az keyvault list-deleted --resource-type vault `
    --query "[?starts_with(name, 'kv-blogbert-') && contains(properties.vaultId, '/resourceGroups/$ProjectRg/')].{n:name, l:properties.location}" -o tsv)
foreach ($line in $deleted | Where-Object { $_ }) {
    $name, $location = $line -split "`t"
    & $az keyvault purge --name $name --location $location
    if ($LASTEXITCODE -ne 0) { throw "Failed to purge Key Vault $name." }
    Write-Host "Step 3 done: purged soft-deleted Key Vault $name."
}
if (-not $deleted) { Write-Host 'Step 3 skipped: no soft-deleted project Key Vault.' }
