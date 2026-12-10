// Phase app (Task 17): installs the BlogBERT app on both VMs with managed run commands, so a rebuild
// needs no SSH. scripts/deploy.ps1 -Phase app packs the committed app/ folder into appArchive.
import { tags, keyVaultName, workspaceName, vmNames } from 'modules/shared.bicep'

param location string = resourceGroup().location

@description('The app/ folder (__init__.py, web, vault) as a base64 tar.gz.')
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

// A changed archive or setting re-runs the script; it is idempotent.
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
