// Phase 1 (and optionally 2): the Task 11 network, firewall, VMs and flow logs in rg-blogbert-sec.
import { tags, keyVaultName } from 'modules/shared.bicep'

param location string = 'eastasia'

@description('Presenter public IP as a /32.')
param operatorIpCidr string

@description('Ed25519 public key for azureuser.')
param adminSshPublicKey string

param enablePaidDdosPlan bool = false

@description('Leave false until firewall traffic has created the AZFW* tables.')
param deploySiemSoar bool = false

@description('Passed to siem-soar.bicep; see there.')
param sentinelServicePrincipalObjectId string = ''
param soarArmed bool = false
param enableAbuseIpdbEnrichment bool = false
@description('Needed only with deploySiemSoar.')
param alertEmails string[] = []

var vaultName = keyVaultName(resourceGroup().id)

module network 'modules/vnetAndFwSubnets.bicep' = {
  name: 'network'
  params: {
    location: location
    enablePaidDdosPlan: enablePaidDdosPlan
  }
}

module firewall 'modules/firewallAndLogs.bicep' = {
  name: 'firewall'
  params: {
    location: location
    firewallSubnetId: network.outputs.firewallSubnetId
    firewallMgmtSubnetId: network.outputs.firewallMgmtSubnetId
    operatorIpCidr: operatorIpCidr
    keyVaultName: vaultName
  }
}

module routes 'modules/routesAndWorkloadSubnets.bicep' = {
  name: 'routes'
  params: {
    location: location
    vnetName: network.outputs.vnetName
    fwPrivateIp: firewall.outputs.fwPrivateIp
    nsgAppId: network.outputs.nsgAppId
    nsgDataId: network.outputs.nsgDataId
  }
}

// Runs after routes, so vm-app-01's first-boot apt traffic already has its path through the firewall.
module compute 'modules/compute.bicep' = {
  name: 'compute'
  params: {
    location: location
    snetAppId: routes.outputs.snetAppId
    snetDataId: routes.outputs.snetDataId
    asgWebId: network.outputs.asgWebId
    asgVaultId: network.outputs.asgVaultId
    adminSshPublicKey: adminSshPublicKey
  }
}

module appVmAccess 'modules/appVmAccess.bicep' = {
  name: 'app-vm-access'
  params: {
    principalId: compute.outputs.appPrincipalId
    lawName: last(split(firewall.outputs.lawId, '/'))
  }
}

module keyVault 'modules/keyVault.bicep' = {
  name: 'key-vault'
  params: {
    location: location
    name: vaultName
    lawId: firewall.outputs.lawId
    appPrincipalId: compute.outputs.appPrincipalId
    // vm-app-01 reaches the vault through the firewall, so its source is the firewall's SNAT address.
    allowedIps: [firewall.outputs.fwPublicIp, replace(operatorIpCidr, '/32', '')]
  }
}

resource flowLogStorage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: 'stblogbert${uniqueString(resourceGroup().id)}'
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: { name: 'Standard_LRS' }
  properties: {
    allowBlobPublicAccess: false
    supportsHttpsTrafficOnly: true
    allowSharedKeyAccess: true // required by Flow Logs
    minimumTlsVersion: 'TLS1_2'
  }
}

module flowLogs 'modules/flowLogs.bicep' = {
  name: 'blogbert-flow-logs'
  scope: resourceGroup('NetworkWatcherRG')
  params: {
    location: location
    vnetId: network.outputs.vnetId
    storageAccountId: flowLogStorage.id
  }
  dependsOn: [routes]
}

module siemSoar 'siem-soar.bicep' = if (deploySiemSoar) {
  name: 'siem-soar'
  params: {
    location: location
    sentinelServicePrincipalObjectId: sentinelServicePrincipalObjectId
    soarArmed: soarArmed
    enableAbuseIpdbEnrichment: enableAbuseIpdbEnrichment
    alertEmails: alertEmails
  }
  dependsOn: [firewall, routes]
}

output fwPublicIp string = firewall.outputs.fwPublicIp
output fwPrivateIp string = firewall.outputs.fwPrivateIp
output fwId string = firewall.outputs.fwId
output lawId string = firewall.outputs.lawId
output lawCustomerId string = firewall.outputs.lawCustomerId
output flowLogStorageName string = flowLogStorage.name
output keyVaultName string = vaultName
