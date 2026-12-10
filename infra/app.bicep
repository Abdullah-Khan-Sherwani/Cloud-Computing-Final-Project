// Phase app (Task 17): installs the BlogBERT app on both VMs with managed run commands, so a rebuild
// needs no SSH. scripts/deploy.ps1 -Phase app packs the committed app/ folder into appArchive.
import { tags, keyVaultName, workspaceName, vmNames } from 'modules/shared.bicep'

param location string = resourceGroup().location

// install.sh gets the archive as one environment variable, and Linux caps a single one at 128 KiB
// (MAX_ARG_STRLEN). It is about 87 KB today; past the limit below, ship it another way (e.g. a blob).
@description('The app/ folder (__init__.py, web, vault) as a base64 tar.gz.')
@maxLength(120000)
param appArchive string

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: workspaceName
}

resource vmData 'Microsoft.Compute/virtualMachines@2024-07-01' existing = {
  name: vmNames.data
}

resource vmApp 'Microsoft.Compute/virtualMachines@2024-07-01' existing = {
  name: vmNames.app
}

var archive = { name: 'APP_TGZ_B64', value: appArchive }

// Every deploy re-runs the script, even with an unchanged archive (ARM re-PUTs the run command);
// install.sh is idempotent, so that is safe.
func runCommand(parameters array) object => {
  source: { script: loadTextContent('../app/deploy/install.sh') }
  parameters: parameters
  asyncExecution: false
  timeoutInSeconds: 900
  treatFailureAsDeploymentFailure: true
}

resource installVault 'Microsoft.Compute/virtualMachines/runCommands@2024-07-01' = {
  parent: vmData
  name: 'install-blogbert'
  location: location
  tags: tags
  properties: runCommand([{ name: 'ROLE', value: 'vault' }, archive])
}

// After the vault, so the web app finds it when it starts.
resource installWeb 'Microsoft.Compute/virtualMachines/runCommands@2024-07-01' = {
  parent: vmApp
  name: 'install-blogbert'
  location: location
  tags: tags
  properties: runCommand([
    { name: 'ROLE', value: 'web' }
    { name: 'LOG_ANALYTICS_WORKSPACE_ID', value: law.properties.customerId }
    { name: 'AZURE_SUBSCRIPTION_ID', value: subscription().subscriptionId }
    { name: 'KEY_VAULT_NAME', value: keyVaultName(resourceGroup().id) }
    archive
  ])
  dependsOn: [installVault]
}
