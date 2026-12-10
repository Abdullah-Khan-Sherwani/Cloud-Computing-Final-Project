<#
.SYNOPSIS
    Lifts the SOAR vault quarantine: disarms la-blogbert-soar via Bicep parameter, removes only the
    nsg-data circuit breaker, then confirms BlogBERT answers 200 over a fresh socket.
.PARAMETER DisarmFirst
    Default $true. Redeploys infra/siem-soar.bicep with soarArmed=false before the rule is removed,
    so no run that starts after this point can re-create the rule.
.PARAMETER SettleSeconds
    Wait after removal, then check again that the rule has not come back. Covers runs already in flight.
#>
[CmdletBinding()]
param(
    [bool]$DisarmFirst = $true,
    [ValidateRange(0, 900)]
    [int]$SettleSeconds = 120
)

. (Join-Path $PSScriptRoot 'blogbert-common.ps1')

$SoarName = 'la-blogbert-soar'
$SoarType = 'Microsoft.Logic/workflows'
$NsgName  = 'nsg-data'
$RuleName = 'Deny-SOAR-Vault-CircuitBreaker'
$RulePrio = 110

Connect-Blogbert
$az = Get-BlogbertAzCli

# 1. Disarm first via the workflow's armed parameter so no delayed or concurrent run can re-create the rule.
if ($DisarmFirst) {
    & (Join-Path $PSScriptRoot 'deploy.ps1') -Phase siem
    $armedVal = (& $az resource show --resource-group $BlogbertRg --name $SoarName --resource-type $SoarType `
        --query 'properties.parameters.armed.value' -o tsv).Trim().ToLower()
    if ($armedVal -ne 'false') { throw "$SoarName still reports parameters.armed='$armedVal' after disarm." }
    Write-Host "Disarmed $SoarName (parameters.armed=false)."
}
else {
    Write-Warning "DisarmFirst is off. Confirm $SoarName is disarmed, or the rule can be re-created."
}

# 2. Remove ONLY the circuit-breaker rule, and only when it is exactly priority 110.
function Get-BlogbertCircuitBreaker {
    $nsg = Get-AzNetworkSecurityGroup -Name $NsgName -ResourceGroupName $BlogbertRg
    $nsg.SecurityRules | Where-Object { $_.Name -eq $RuleName }
}

$rule = Get-BlogbertCircuitBreaker
if (-not $rule) {
    Write-Host "$RuleName is already absent from $NsgName."
}
else {
    if ($rule.Priority -ne $RulePrio) { throw "$RuleName has priority $($rule.Priority), expected $RulePrio. Refusing to delete." }
    $nsg = Get-AzNetworkSecurityGroup -Name $NsgName -ResourceGroupName $BlogbertRg
    Remove-AzNetworkSecurityRuleConfig -Name $RuleName -NetworkSecurityGroup $nsg | Set-AzNetworkSecurityGroup | Out-Null
}

# 3. Verify removal from a fresh read, then again after the settle window.
if (Get-BlogbertCircuitBreaker) { throw "$RuleName is still present on $NsgName after removal." }
if ($SettleSeconds -gt 0) {
    Write-Host "Waiting $SettleSeconds s for in-flight SOAR runs, then re-checking..."
    Start-Sleep -Seconds $SettleSeconds
    if (Get-BlogbertCircuitBreaker) {
        throw "$RuleName was re-created during the settle window. Check $SoarName run history before retrying."
    }
}
Write-Host "Verified: $RuleName absent from $NsgName."

# 4. Fresh-socket test through the public ingress. /api/v1/vault/status crosses app -> vault (TCP 5000).
$ingressIp = Get-BlogbertIngressIp
$url = "https://$ingressIp/api/v1/vault/status"
Invoke-BlogbertRetry -Attempts 12 -What "HTTP 200 from $url" -Test {
    (Get-BlogbertHttpCode -Url $url) -eq '200'
}
Write-Host "QUARANTINE LIFTED  $(Get-UtcStamp)  BlogBERT vault path returned 200 OK over a fresh socket."
