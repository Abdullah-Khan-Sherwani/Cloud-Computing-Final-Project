<#
.SYNOPSIS
    Stops the billable compute of the demo: deallocates afw-blogbert, then vm-app-01 and vm-data-01.
.DESCRIPTION
    Run after every session. Each step is verified with a fresh read, and the script throws on the first
    failure. Public IPs, OS disks, Log Analytics ingestion and storage keep billing while stopped.
    Microsoft-documented Basic SKU lifecycle: Deallocate() then Set-AzFirewall.
#>
[CmdletBinding()]
param()

. (Join-Path $PSScriptRoot 'blogbert-common.ps1')
Connect-Blogbert

# 1. Firewall: deallocate and commit.
$azfw = Get-BlogbertFirewall
$azfw.Deallocate()
Set-AzFirewall -AzureFirewall $azfw | Out-Null

# 2. Fresh read-back: no IP configurations and no management configuration.
$check = Get-BlogbertFirewall
if (@($check.IpConfigurations).Count -ne 0 -or $null -ne $check.ManagementIpConfiguration) {
    throw 'afw-blogbert is still allocated after Deallocate(). Check the portal before leaving the session.'
}

# 3. VMs: Stop-AzVM deallocates by default (it does not keep them provisioned).
foreach ($vm in $BlogbertVms) {
    Stop-AzVM -ResourceGroupName $BlogbertRg -Name $vm -Force | Out-Null
}

# 4. Fresh status check for each VM.
foreach ($vm in $BlogbertVms) {
    $state = Get-BlogbertVmPowerState -Name $vm
    if ($state -ne 'PowerState/deallocated') { throw "$vm is '$state', expected PowerState/deallocated." }
}

Write-Host ''
Write-Host "SHUTDOWN RECEIPT  $(Get-UtcStamp)"
Write-Host '  afw-blogbert : deallocated (0 IP configurations, no management configuration)  Firewall hourly: $0.00/hr'
foreach ($vm in $BlogbertVms) {
    Write-Host "  $vm : PowerState/deallocated  VM compute hourly: `$0.00/hr"
}
Write-Host '  Still billed while stopped: pip-afw-ingress and pip-afw-mgmt (static public IPs), OS disks,'
Write-Host '  Log Analytics ingestion, storage account, Logic App and alert runs.'
