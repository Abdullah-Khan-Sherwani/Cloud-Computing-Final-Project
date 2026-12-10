<#
.SYNOPSIS
    Puts the operator token into the project Key Vault and creates the self-signed TLS certificate there.
.DESCRIPTION
    vm-app-01 reads both at boot with its managed identity (app/web/fetch-secrets.sh). The token goes in
    with "az keyvault secret set --file", so its value never appears on a command line or in output. The
    certificate is generated inside Key Vault as PEM; it is created only when missing. Run after the core
    phase and before the app phase. Retries cover the few minutes RBAC takes to reach the data plane.
.PARAMETER TokenPath
    File holding only the operator token. Default ~/.ssh/blogbert-operator-token.txt.
#>
[CmdletBinding()]
param(
    [string]$TokenPath = (Join-Path $env:USERPROFILE '.ssh\blogbert-operator-token.txt')
)

. (Join-Path $PSScriptRoot 'blogbert-common.ps1')

if (-not (Test-Path -LiteralPath $TokenPath)) { throw "Token file not found: $TokenPath" }
$az = Get-BlogbertAzCli
& $az account set --subscription $BlogbertSubscription
if ($LASTEXITCODE -ne 0) { throw "Could not select subscription '$BlogbertSubscription'." }
$vault = Get-BlogbertKeyVaultName

# The vault admits only the firewall egress and the operator IP given to the core deploy; a changed
# operator IP is added here (the next core deploy resets the list).
$myIp = Get-BlogbertPublicIp
$allowed = @(& $az keyvault show --name $vault --query 'properties.networkAcls.ipRules[].value' -o tsv)
if ($allowed -notcontains $myIp -and $allowed -notcontains "$myIp/32") {
    & $az keyvault network-rule add --name $vault --ip-address $myIp -o none
    if ($LASTEXITCODE -ne 0) { throw "Could not add this machine's IP to the $vault firewall." }
    Write-Host "Added this machine's IP to the $vault firewall."
}

# Upload the trimmed value: a CRLF-saved or padded token file would otherwise store a token that never
# matches (silent 401s). A private temp file keeps the value off the command line.
$token = [IO.File]::ReadAllText($TokenPath).Trim()
if (-not $token) { throw "Token file is empty: $TokenPath" }
$tokenFile = Join-Path ([IO.Path]::GetTempPath()) 'blogbert-operator-token.trimmed'
[IO.File]::WriteAllText($tokenFile, $token, (New-Object Text.UTF8Encoding $false))
Remove-Variable token
try {
    Invoke-BlogbertRetry -Attempts 12 -DelaySeconds 20 -What "write $BlogbertTokenSecret to $vault" -Test {
        & $az keyvault secret set --vault-name $vault --name $BlogbertTokenSecret --file $tokenFile --encoding utf-8 -o none
        $LASTEXITCODE -eq 0
    }
}
finally {
    Remove-Item -LiteralPath $tokenFile
}
Write-Host "Stored $BlogbertTokenSecret in $vault (value not printed)."

$certs = @(& $az keyvault certificate list --vault-name $vault --query '[].name' -o tsv)
if ($certs -contains $BlogbertTlsCert) {
    Write-Host "Certificate $BlogbertTlsCert already exists in $vault; kept."
}
else {
    # PEM so nginx can read key and certificate from the one secret. Key Vault has no IP SANs, so the
    # browser warns either way; the point is encryption, not identity.
    $policy = @{
        issuerParameters         = @{ name = 'Self' }
        keyProperties            = @{ exportable = $true; keyType = 'RSA'; keySize = 2048; reuseKey = $false }
        secretProperties         = @{ contentType = 'application/x-pem-file' }
        x509CertificateProperties = @{
            subject           = 'CN=blogbert-demo'
            validityInMonths  = 12
            keyUsage          = @('digitalSignature', 'keyEncipherment')
            ekus              = @('1.3.6.1.5.5.7.3.1')
        }
    } | ConvertTo-Json -Depth 5
    $policyFile = Join-Path ([IO.Path]::GetTempPath()) 'blogbert-tls-policy.json'
    [IO.File]::WriteAllText($policyFile, $policy, (New-Object Text.UTF8Encoding $false))
    Invoke-BlogbertRetry -Attempts 12 -DelaySeconds 20 -What "create $BlogbertTlsCert in $vault" -Test {
        & $az keyvault certificate create --vault-name $vault --name $BlogbertTlsCert --policy "@$policyFile" -o none
        $LASTEXITCODE -eq 0
    }
    Remove-Item -LiteralPath $policyFile
    Write-Host "Created self-signed certificate $BlogbertTlsCert in $vault."
}

$status = & $az keyvault certificate show --vault-name $vault --name $BlogbertTlsCert --query 'attributes.enabled' -o tsv
if ($status -ne 'true') { throw "$BlogbertTlsCert is not enabled in $vault." }
Write-Host "VAULT SECRETS READY  $(Get-UtcStamp)  $vault : $BlogbertTokenSecret, $BlogbertTlsCert"
