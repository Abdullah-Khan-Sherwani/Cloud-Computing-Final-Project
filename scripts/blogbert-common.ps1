# Shared names and helpers for scripts/*.ps1. Dot-source it; do not run it directly.
# Names come from Interface Contract v1.0. Change a name here only if the contract changes.

$ErrorActionPreference = 'Stop'

$BlogbertSubscription = 'Azure for Students'
$BlogbertRg           = 'rg-blogbert-sec'
$BlogbertRgGov        = 'rg-blogbert-gov'
$BlogbertLocation     = 'eastasia'
$BlogbertFirewall     = 'afw-blogbert'
$BlogbertVnet         = 'vnet-blogbert-ea'
$BlogbertPipIngress   = 'pip-afw-ingress'
$BlogbertPipMgmt      = 'pip-afw-mgmt'
$BlogbertVms          = @('vm-app-01', 'vm-data-01')
$BlogbertWorkspace    = 'law-blogbert-sec'
# Content Hub solutions that provide the Azure Firewall and Azure Activity data connectors.
$BlogbertSentinelSolutions = @('sentinel4azurefirewall.sentinel4azurefirewall', 'azuresentinel.azure-sentinel-solution-azureactivity')
# Key Vault object names; app/web/fetch-secrets.sh reads the same two.
$BlogbertTokenSecret  = 'blogbert-operator-token'
$BlogbertTlsCert      = 'blogbert-tls'
# RFC 5737 documentation sentinel. Every IP group must keep it, so no group is ever empty.
$BlogbertSentinelCidr = '198.51.100.254/32'

function Connect-Blogbert {
    if (-not (Get-AzContext)) { throw 'No Azure context. Run Connect-AzAccount first.' }
    Set-AzContext -Subscription $BlogbertSubscription | Out-Null
}

function Get-BlogbertAzCli {
    $cmd = Get-Command az -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $fallback = Join-Path $env:USERPROFILE '.local\azure-cli\bin\az.cmd'
    if (Test-Path -LiteralPath $fallback) { return $fallback }
    throw 'Azure CLI (az) not found on PATH or in ~/.local/azure-cli/bin.'
}

function Get-UtcStamp {
    (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Get-BlogbertFirewall {
    # Always a fresh read. Never reuse an object across Allocate/Deallocate.
    Get-AzFirewall -Name $BlogbertFirewall -ResourceGroupName $BlogbertRg
}

function Get-BlogbertVmPowerState {
    param([Parameter(Mandatory)][string]$Name)
    $vm = Get-AzVM -ResourceGroupName $BlogbertRg -Name $Name -Status
    ($vm.Statuses | Where-Object { $_.Code -like 'PowerState/*' }).Code
}

function Get-BlogbertKeyVaultName {
    # The vault name carries a uniqueString suffix from Bicep (shared.bicep keyVaultName).
    $az = Get-BlogbertAzCli
    $name = & $az keyvault list --resource-group $BlogbertRg --query "[?starts_with(name, 'kv-blogbert-')].name | [0]" -o tsv
    if ($LASTEXITCODE -ne 0 -or -not $name) { throw "No kv-blogbert-* Key Vault in $BlogbertRg. Deploy the core phase first." }
    $name.Trim()
}

function Get-BlogbertIngressIp {
    (Get-AzPublicIpAddress -Name $BlogbertPipIngress -ResourceGroupName $BlogbertRg).IpAddress
}

function Get-BlogbertPublicIp {
    # Presenter's public IPv4 as Azure will see it. curl.exe, not Invoke-RestMethod: once the Az
    # modules load, Windows PowerShell's .NET HTTPS stack fails these lookups intermittently.
    $urls = 'https://ifconfig.me/ip', 'https://checkip.amazonaws.com', 'https://api.ipify.org'
    for ($try = 1; $try -le 3; $try++) {
        foreach ($url in $urls) {
            $ip = "$(& curl.exe -s -4 --max-time 10 $url)".Trim()
            if ($ip -match '^\d{1,3}(\.\d{1,3}){3}$') { return $ip }
            Write-Warning "Public IP lookup failed at $url (attempt $try)"
        }
    }
    throw "Could not detect the presenter public IPv4 ($($urls -join ', ') all failed 3 times)."
}

function Get-BlogbertHttpCode {
    # curl.exe with "Connection: close" opens a fresh TCP socket, like the app does. -k: the
    # :443 certificate is self-signed. Returns the 3-digit code, or 000 when no HTTP response came back.
    param([Parameter(Mandatory)][string]$Url)
    & curl.exe -sk -o NUL -w '%{http_code}' -H 'Connection: close' --max-time 10 $Url
}

function Invoke-BlogbertRetry {
    param(
        [Parameter(Mandatory)][scriptblock]$Test,
        [Parameter(Mandatory)][string]$What,
        [int]$Attempts = 6,
        [int]$DelaySeconds = 10
    )
    for ($i = 1; $i -le $Attempts; $i++) {
        if (& $Test) { return }
        if ($i -lt $Attempts) { Start-Sleep -Seconds $DelaySeconds }
    }
    throw "Timed out after $Attempts attempts waiting for: $What"
}

function Set-BlogbertIpGroup {
    # Replaces the group's content. Refuses any list without the sentinel.
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string[]]$Cidrs
    )
    $Cidrs = @($Cidrs | Select-Object -Unique)
    if ($Cidrs -notcontains $BlogbertSentinelCidr) { throw "Refusing to write $Name without sentinel $BlogbertSentinelCidr." }
    $ipg = Get-AzIpGroup -Name $Name -ResourceGroupName $BlogbertRg
    $ipg.IpAddresses.Clear()
    foreach ($c in $Cidrs) { $ipg.IpAddresses.Add($c) }
    Set-AzIpGroup -IpGroup $ipg | Out-Null
}
