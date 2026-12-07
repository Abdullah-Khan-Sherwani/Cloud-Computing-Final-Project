<#
.SYNOPSIS
    Overnight watchdog: shows whether the firewall or VMs are still running, plus month-to-date cost.
.DESCRIPTION
    Read-only by default. With -AutoStopIfIdle it runs stop-demo.ps1 when the firewall is allocated and
    its Throughput metric shows no traffic for -IdleMinutes. If the metric has no data, it does not stop;
    it warns instead, so run stop-demo.ps1 by hand.
.PARAMETER IdleMinutes
    Look-back window for the idle check (5 to 1440).
#>
[CmdletBinding()]
param(
    [switch]$AutoStopIfIdle,
    [ValidateRange(5, 1440)]
    [int]$IdleMinutes = 60
)

. (Join-Path $PSScriptRoot 'blogbert-common.ps1')
Connect-Blogbert

Write-Host "BLOGBERT USAGE CHECK  $(Get-UtcStamp)"
Write-Host ''

# (a) Firewall allocation state.
$fw = Get-BlogbertFirewall
$allocated = @($fw.IpConfigurations).Count -gt 0
if ($allocated) {
    Write-Warning 'AZURE FIREWALL afw-blogbert IS ALLOCATED. It bills hourly while allocated. Run scripts/stop-demo.ps1 when the session ends.'
}
else {
    Write-Host 'Firewall afw-blogbert : deallocated (OK)'
}

# (b) VM power states.
$anyVmRunning = $false
foreach ($vm in $BlogbertVms) {
    $state = Get-BlogbertVmPowerState -Name $vm
    if ($state -ne 'PowerState/deallocated') { $anyVmRunning = $true }
    Write-Host ('{0,-20} : {1}' -f $vm, $state)
}
if ($anyVmRunning) { Write-Warning 'One or more VMs are not deallocated. They bill compute while running.' }

# (c) Month-to-date cost from the Azure CLI, grouped by resource group. Cost data can lag 24-48 hours.
$az = Get-BlogbertAzCli
$start = (Get-Date -Day 1).ToString('yyyy-MM-dd')
$end = (Get-Date).ToString('yyyy-MM-dd')
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$usage = & $az consumption usage list --start-date $start --end-date $end --only-show-errors -o json
$usageExit = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($usageExit -ne 0 -or -not $usage) {
    Write-Warning 'az consumption usage list unavailable or throttled; check Azure Cost Analysis / Education Hub in the portal.'
}
else {
    $rows = @($usage | ConvertFrom-Json | Where-Object { $null -ne $_ })
    Write-Host ''
    if ($rows.Count -eq 0) {
        Write-Host "Month-to-date cost ($start to $end): no usage rows returned via CLI yet (Azure for Students cost data lags 24-48h; check Education Hub / Cost Analysis)."
    }
    else {
        $firstWithCurrency = $rows | Where-Object { $_.PSObject.Properties['currency'] -and $_.currency } | Select-Object -First 1
        $currency = if ($firstWithCurrency) { $firstWithCurrency.currency } else { 'USD' }
        Write-Host "Month-to-date cost ($start to $end, $currency; may lag 24-48h):"
        $rows | Group-Object {
            if ($_.instanceId -match '/resourceGroups/([^/]+)/') { $Matches[1].ToLower() } else { '(subscription-level)' }
        } | Sort-Object Name | ForEach-Object {
            $sum = [decimal]0
            foreach ($r in $_.Group) {
                $parsed = [decimal]0
                if ($null -ne $r.pretaxCost -and [decimal]::TryParse([string]$r.pretaxCost, [Globalization.NumberStyles]::Any, [Globalization.CultureInfo]::InvariantCulture, [ref]$parsed)) {
                    $sum += $parsed
                }
            }
            Write-Host ('  {0,-30} {1,10:N2}' -f $_.Name, $sum)
        }
    }
}

# Idle check: firewall Throughput metric over the window. Returns 'idle', 'active' or 'unknown'.
function Get-BlogbertFirewallActivity {
    param($Firewall, [int]$Minutes)
    $az = Get-BlogbertAzCli
    $json = & $az monitor metrics list --resource $Firewall.Id --metric Throughput --aggregation Average `
        --interval PT5M --offset "$($Minutes)m" -o json
    if ($LASTEXITCODE -ne 0) { return 'unknown' }
    $points = @(($json | ConvertFrom-Json).value | ForEach-Object { $_.timeseries } | ForEach-Object { $_.data })
    $values = @($points | ForEach-Object { $_.average } | Where-Object { $null -ne $_ })
    if ($values.Count -eq 0) { return 'unknown' }
    if (@($values | Where-Object { $_ -gt 0 }).Count -gt 0) { return 'active' }
    'idle'
}

if ($AutoStopIfIdle) {
    if (-not $allocated) {
        Write-Host ''
        Write-Host 'Auto-stop: firewall already deallocated; nothing to stop automatically.'
        if ($anyVmRunning) { Write-Warning 'VMs are running with the firewall deallocated. Run scripts/stop-demo.ps1.' }
    }
    else {
        $activity = Get-BlogbertFirewallActivity -Firewall $fw -Minutes $IdleMinutes
        switch ($activity) {
            'idle' {
                Write-Host "Auto-stop: no firewall throughput in the last $IdleMinutes minutes. Running stop-demo.ps1."
                & (Join-Path $PSScriptRoot 'stop-demo.ps1')
            }
            'active' { Write-Host "Auto-stop: firewall carried traffic in the last $IdleMinutes minutes. Not stopping." }
            'unknown' { Write-Warning 'Auto-stop: no Throughput data. NOT stopping. Run scripts/stop-demo.ps1 manually if the demo is over.' }
        }
    }
}
