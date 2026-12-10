<#
.SYNOPSIS
    Brings the demo up: allocates afw-blogbert, reconciles the 4 UDRs to its private IP, syncs the
    presenter /32 into the IP groups, starts the VMs, then verifies routes and /health.
.PARAMETER ExtraClientIps
    Evaluator IPv4 addresses to keep in ipg-demo-clients (a /32 is added to each). Anything not listed
    here is removed from ipg-demo-clients on every run, so pass the full evaluator list each time.
#>
[CmdletBinding()]
param(
    [ValidatePattern('^\d{1,3}(\.\d{1,3}){3}$')]
    [string[]]$ExtraClientIps = @()
)

. (Join-Path $PSScriptRoot 'blogbert-common.ps1')
Connect-Blogbert

# 1. Allocate the Basic firewall with the 3-argument overload (vnet, ingress PIP, management PIP).
$fw = Get-BlogbertFirewall
if (@($fw.IpConfigurations).Count -gt 0) {
    Write-Host 'afw-blogbert already allocated; skipping Allocate().'
}
else {
    $vnet       = Get-AzVirtualNetwork -Name $BlogbertVnet -ResourceGroupName $BlogbertRg
    $pipIngress = Get-AzPublicIpAddress -Name $BlogbertPipIngress -ResourceGroupName $BlogbertRg
    $pipMgmt    = Get-AzPublicIpAddress -Name $BlogbertPipMgmt -ResourceGroupName $BlogbertRg
    $fw.Allocate($vnet, @($pipIngress), $pipMgmt)
    Set-AzFirewall -AzureFirewall $fw | Out-Null
}

# 2. Fresh read-back: the private IP every UDR must point to. It sits in AzureFirewallSubnet 10.11.0.0/26.
$fw = Get-BlogbertFirewall
if (@($fw.IpConfigurations).Count -eq 0) { throw 'afw-blogbert has no IP configuration after Allocate().' }
$fwPrivateIp = $fw.IpConfigurations[0].PrivateIPAddress
if ($fwPrivateIp -notmatch '^10\.11\.0\.([0-9]|[1-5][0-9]|6[0-3])$') {
    throw "Unexpected firewall private IP '$fwPrivateIp' (expected 10.11.0.0/26)."
}

# 3. Reconcile all 4 routes (contract section 2) to the current firewall IP.
$routes = [ordered]@{
    'rt-app'  = @(
        @{ Name = 'udr-app-default'; Prefix = '0.0.0.0/0' },
        @{ Name = 'udr-app-to-data'; Prefix = '10.11.2.0/24' })
    'rt-data' = @(
        @{ Name = 'udr-data-default'; Prefix = '0.0.0.0/0' },
        @{ Name = 'udr-data-to-app'; Prefix = '10.11.1.0/24' })
}
foreach ($rtName in $routes.Keys) {
    $rt = Get-AzRouteTable -Name $rtName -ResourceGroupName $BlogbertRg
    foreach ($route in $routes[$rtName]) {
        # Set-AzRouteConfig adds or updates by name; Set-AzRouteTable commits.
        $rt = Set-AzRouteConfig -RouteTable $rt -Name $route.Name -AddressPrefix $route.Prefix `
            -NextHopType VirtualAppliance -NextHopIpAddress $fwPrivateIp
    }
    Set-AzRouteTable -RouteTable $rt | Out-Null
}
foreach ($rtName in $routes.Keys) {
    $fresh = Get-AzRouteTable -Name $rtName -ResourceGroupName $BlogbertRg
    foreach ($route in $routes[$rtName]) {
        $live = $fresh.Routes | Where-Object { $_.Name -eq $route.Name }
        if (-not $live -or $live.NextHopIpAddress -ne $fwPrivateIp -or $live.AddressPrefix -ne $route.Prefix) {
            throw "Route $rtName/$($route.Name) does not point $($route.Prefix) at $fwPrivateIp after reconcile."
        }
    }
}

# 4. Presenter /32 plus evaluator /32s into the IP groups. The sentinel is always kept by the helper.
$presenter = Get-BlogbertPublicIp
Set-BlogbertIpGroup -Name 'ipg-admin-ips' -Cidrs @("$presenter/32", $BlogbertSentinelCidr)
Set-BlogbertIpGroup -Name 'ipg-demo-clients' -Cidrs (@("$presenter/32") + @($ExtraClientIps | ForEach-Object { "$_/32" }) + $BlogbertSentinelCidr)

# 5. Start the data tier first, so the app never comes up before the vault.
Start-AzVM -ResourceGroupName $BlogbertRg -Name 'vm-data-01' | Out-Null
Start-AzVM -ResourceGroupName $BlogbertRg -Name 'vm-app-01' | Out-Null

# 6. Effective routes on each NIC must show both UDRs via the firewall.
$expectedPrefixes = @{
    'nic-app-01'  = @('0.0.0.0/0', '10.11.2.0/24')
    'nic-data-01' = @('0.0.0.0/0', '10.11.1.0/24')
}
foreach ($nic in $expectedPrefixes.Keys) {
    Invoke-BlogbertRetry -What "effective routes on $nic" -Test {
        $eff = @(Get-AzEffectiveRouteTable -NetworkInterfaceName $nic -ResourceGroupName $BlogbertRg)
        foreach ($prefix in $expectedPrefixes[$nic]) {
            $hit = $eff | Where-Object {
                ($_.AddressPrefix -join ',') -eq $prefix -and
                ($_.NextHopIpAddress -join ',') -eq $fwPrivateIp -and
                $_.NextHopType -eq 'VirtualAppliance'
            }
            if (-not $hit) { return $false }
        }
        $true
    }
}

# 7. Smoke test through the public ingress. Retries cover DNAT propagation and app start-up.
$ingressIp = Get-BlogbertIngressIp
Invoke-BlogbertRetry -Attempts 12 -What 'HTTP 200 on /health via pip-afw-ingress' -Test {
    (Get-BlogbertHttpCode -Url "https://$ingressIp/health") -eq '200'
}

Write-Host ''
Write-Host "STARTUP RECEIPT  $(Get-UtcStamp)"
Write-Host "  afw-blogbert private IP : $fwPrivateIp"
Write-Host '  UDRs reconciled         : rt-app (2 routes), rt-data (2 routes), all via the firewall'
Write-Host '  IP groups synced        : ipg-admin-ips and ipg-demo-clients (presenter /32 + sentinel kept)'
Write-Host '  Effective routes        : nic-app-01 and nic-data-01 verified'
Write-Host '  Smoke test              : GET /health via pip-afw-ingress returned 200'
