<#
.SYNOPSIS
    Phased Bicep deployment helper. Each phase maps to one template under infra/.
.PARAMETER Phase
    governance = infra/governance-shared.bicep   (subscription scope, durable rg-blogbert-gov)
    core       = infra/main.bicep                (rg-blogbert-sec; needs SSH public key and operator /32)
    siem       = infra/siem-soar.bicep           (rg-blogbert-sec; run after the first AZFW* rows exist)
    rg-gov     = infra/rg-governance.bicep       (rg-blogbert-sec; RG budget, tag and guardrail policies)
    app        = infra/app.bicep                 (rg-blogbert-sec; installs the committed app/ on both VMs;
                                                  VMs running, after set-vault-secrets.ps1)
    autostop   = infra/auto-stop.bicep           (rg-blogbert-sec; nightly 02:00 PKT stop Logic App)
.PARAMETER WhatIf
    Run "az deployment ... what-if" instead of creating anything.
.PARAMETER SshPublicKeyPath
    Ed25519 public key for the core phase. Defaults to ~/.ssh/blogbert_ed25519.pub (falling back to
    .army/blogbert-build/keys/id_ed25519.pub). Only the public key is read, and only its type and base64 part are sent.
.PARAMETER OperatorIpCidr
    Operator /32 CIDR for core phase IP groups. Auto-detected via Get-BlogbertPublicIp when omitted.
.PARAMETER SoarArmed
    Arm the SOAR Logic App during the siem phase (default is disarmed / false).
.PARAMETER SentinelSpObjectId
    Object ID of Microsoft Sentinel Automation SP (98785600-1bb7-4fb9-b9fa-19afe2c8a360). Looked up
    automatically when omitted; left empty if tenant Graph lookup is restricted.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('governance', 'core', 'siem', 'rg-gov', 'app', 'autostop')]
    [string]$Phase,

    [switch]$WhatIf,

    [string]$SshPublicKeyPath,

    [string]$OperatorIpCidr,

    [switch]$SoarArmed,

    [string]$SentinelSpObjectId
)

. (Join-Path $PSScriptRoot 'blogbert-common.ps1')

$az = Get-BlogbertAzCli
$repoRoot = Split-Path -Parent $PSScriptRoot
$phases = @{
    'governance' = @{ Scope = 'sub';   Template = 'infra/governance-shared.bicep' }
    'core'       = @{ Scope = 'group'; Template = 'infra/main.bicep'              }
    'siem'       = @{ Scope = 'group'; Template = 'infra/siem-soar.bicep'         }
    'rg-gov'     = @{ Scope = 'group'; Template = 'infra/rg-governance.bicep'     }
    'app'        = @{ Scope = 'group'; Template = 'infra/app.bicep'               }
    'autostop'   = @{ Scope = 'group'; Template = 'infra/auto-stop.bicep'         }
}
$spec = $phases[$Phase]

$templatePath = Join-Path $repoRoot $spec.Template
if (-not (Test-Path -LiteralPath $templatePath)) { throw "Template not found: $templatePath" }

& $az account set --subscription $BlogbertSubscription
if ($LASTEXITCODE -ne 0) { throw "Could not select subscription '$BlogbertSubscription'." }

if ($Phase -eq 'core') {
    $exists = (& $az group exists --name $BlogbertRg).Trim()
    if ($exists -ne 'true') {
        if ($WhatIf) {
            throw "Resource group '$BlogbertRg' does not exist yet. Create it before running -WhatIf."
        }
        & $az group create --name $BlogbertRg --location $BlogbertLocation `
            --tags project=blogbert-task11 owner=abdullah environment=azure-demo -o none
        if ($LASTEXITCODE -ne 0) { throw "Failed to create resource group '$BlogbertRg'." }
    }
}

$verb = if ($WhatIf) { 'what-if' } else { 'create' }
# Values that must stay off the command line and out of the output go in a temporary parameters file.
$fileParams = @{}
$deployName = "blogbert-$Phase-$(Get-Date -Format 'yyyyMMddHHmmss')"
$azArgs = @('deployment', $spec.Scope, $verb, '--name', $deployName, '--template-file', $templatePath)

if ($spec.Scope -eq 'sub') {
    $azArgs += @('--location', $BlogbertLocation)
}
else {
    $azArgs += @('--resource-group', $BlogbertRg)
}

if ($Phase -eq 'core') {
    if (-not $SshPublicKeyPath) {
        $homeKey = Join-Path $env:USERPROFILE '.ssh\blogbert_ed25519.pub'
        $localKey = Join-Path $repoRoot '.army/blogbert-build/keys/id_ed25519.pub'
        $SshPublicKeyPath = if (Test-Path -LiteralPath $homeKey) { $homeKey } else { $localKey }
    }
    if (-not (Test-Path -LiteralPath $SshPublicKeyPath)) {
        throw "SSH public key not found at $SshPublicKeyPath. Pass -SshPublicKeyPath."
    }
    $line = (Get-Content -LiteralPath $SshPublicKeyPath -TotalCount 1).Trim()
    # Accept only an ssh-ed25519 public key. This also refuses a private key by mistake.
    $key = [regex]::Match($line, '^(ssh-ed25519) ([A-Za-z0-9+/=]+)')
    if (-not $key.Success) { throw "$SshPublicKeyPath is not an ssh-ed25519 public key line." }
    if (-not $OperatorIpCidr) { $OperatorIpCidr = "$(Get-BlogbertPublicIp)/32" }
    $azArgs += @('--parameters',
        "operatorIpCidr=$OperatorIpCidr",
        "adminSshPublicKey=$($key.Groups[1].Value) $($key.Groups[2].Value)")
    Write-Host "Loaded ssh-ed25519 public key from $SshPublicKeyPath (value not printed); operatorIpCidr=$OperatorIpCidr."
}
elseif ($Phase -eq 'siem') {
    if (-not $SentinelSpObjectId) {
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $lookup = & $az ad sp show --id 98785600-1bb7-4fb9-b9fa-19afe2c8a360 --query id -o tsv --only-show-errors
        $lookupExit = $LASTEXITCODE
        $ErrorActionPreference = $prevEap
        if ($lookupExit -eq 0 -and $lookup) { $SentinelSpObjectId = $lookup.Trim() }
    }
    $armedStr = if ($SoarArmed) { 'true' } else { 'false' }
    $azArgs += @('--parameters', "soarArmed=$armedStr", "sentinelServicePrincipalObjectId=$SentinelSpObjectId")
    Write-Host "SIEM/SOAR parameters: soarArmed=$armedStr, sentinelSpPresent=$([bool]$SentinelSpObjectId)."
}
elseif ($Phase -eq 'app') {
    # Ship what is committed, as stored (LF; autocrlf would add CR because a subtree archive cannot see
    # the root .gitattributes). The archive is too long for a command line, so it goes in a parameters file.
    $archive = Join-Path ([IO.Path]::GetTempPath()) 'blogbert-app.tgz'
    & git -C $repoRoot -c core.autocrlf=false archive --format=tar.gz -o $archive HEAD:app __init__.py web vault
    if ($LASTEXITCODE -ne 0) { throw '[app] git archive failed.' }
    $fileParams.appArchive = @{ value = [Convert]::ToBase64String([IO.File]::ReadAllBytes($archive)) }
    Remove-Item -LiteralPath $archive
    Write-Host "[app] Packed app/ from commit $((& git -C $repoRoot rev-parse --short HEAD).Trim())."
}

if ($Phase -in 'governance', 'siem') {
    # Alert recipients are personal data: an environment variable or the git-ignored .env, never the repo.
    $emails = $env:BLOGBERT_ALERT_EMAILS
    $envFile = Join-Path $repoRoot '.env'
    if (-not $emails -and (Test-Path -LiteralPath $envFile)) {
        $line = Select-String -LiteralPath $envFile -Pattern '^BLOGBERT_ALERT_EMAILS=(.+)$' | Select-Object -First 1
        if ($line) { $emails = $line.Matches[0].Groups[1].Value }
    }
    $emailList = @("$emails" -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not $emailList) {
        throw "[$Phase] Set BLOGBERT_ALERT_EMAILS (comma-separated alert recipients) in the environment or in the git-ignored .env at the repository root."
    }
    $fileParams.alertEmails = @{ value = $emailList }
    Write-Host "[$Phase] Alert recipients loaded: $($emailList.Count) (not printed)."
}

$paramFile = $null
if ($fileParams.Count) {
    $paramFile = Join-Path ([IO.Path]::GetTempPath()) "blogbert-$Phase.parameters.json"
    [IO.File]::WriteAllText($paramFile, (@{ parameters = $fileParams } | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
    $azArgs += @('--parameters', "@$paramFile", '-o', 'none')
}

Write-Host "[$Phase] az deployment $($spec.Scope) $verb --template-file $($spec.Template)"
& $az @azArgs
$deployExit = $LASTEXITCODE
if ($paramFile) { Remove-Item -LiteralPath $paramFile }
if ($deployExit -ne 0) { throw "[$Phase] $verb failed with exit code $deployExit." }
Write-Host "[$Phase] $verb finished at $(Get-UtcStamp)."

# Content Hub solutions bring the Azure Firewall and Azure Activity data connectors. Installing one
# deploys its packaged template, as the portal does. Already-installed solutions are skipped.
if ($Phase -eq 'siem' -and -not $WhatIf) {
    $subId = (& $az account show --query id -o tsv).Trim()
    $sentinelApi = "https://management.azure.com/subscriptions/$subId/resourceGroups/$BlogbertRg/providers/" +
        "Microsoft.OperationalInsights/workspaces/$BlogbertWorkspace/providers/Microsoft.SecurityInsights"
    $installed = @(& $az rest --method get --url "$sentinelApi/contentPackages?api-version=2024-09-01" `
        --query 'value[].properties.contentId' -o tsv)
    foreach ($contentId in $BlogbertSentinelSolutions) {
        if ($installed -contains $contentId) { Write-Host "[siem] Solution $contentId already installed."; continue }
        $packageId = "$(& $az rest --method get --url "$sentinelApi/contentProductPackages?api-version=2024-09-01" `
            --query "value[?properties.contentId=='$contentId'].name | [0]" -o tsv)".Trim()
        if (-not $packageId) { throw "[siem] Solution $contentId not found in the Content Hub catalog." }
        # The packaged template is large and may hold non-ASCII text: read az output as UTF-8.
        $prevEncoding = [Console]::OutputEncoding
        $env:PYTHONIOENCODING = 'utf-8'
        [Console]::OutputEncoding = [Text.Encoding]::UTF8
        $template = & $az rest --method get --url "$sentinelApi/contentProductPackages/$packageId`?api-version=2024-09-01" `
            --query 'properties.packagedContent' -o json
        [Console]::OutputEncoding = $prevEncoding
        if ($LASTEXITCODE -ne 0) { throw "[siem] Could not read the package for $contentId." }
        $templateFile = Join-Path ([IO.Path]::GetTempPath()) "$packageId.json"
        [IO.File]::WriteAllText($templateFile, ($template -join "`n"), (New-Object Text.UTF8Encoding $false))
        & $az deployment group create --resource-group $BlogbertRg --name "blogbert-solution-$(Get-Date -Format 'yyyyMMddHHmmss')" `
            --template-file $templateFile --parameters "workspace=$BlogbertWorkspace" "workspace-location=$BlogbertLocation" -o none
        $deployExit = $LASTEXITCODE
        Remove-Item -LiteralPath $templateFile
        if ($deployExit -ne 0) { throw "[siem] Installing solution $contentId failed." }
        Write-Host "[siem] Installed solution $contentId."
    }
}
