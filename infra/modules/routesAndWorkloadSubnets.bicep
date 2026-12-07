// Symmetric UDRs through the firewall, and the two workload subnets (single owner).
import { tags } from 'shared.bicep'

param location string
param vnetName string
param fwPrivateIp string
param nsgAppId string
param nsgDataId string

func viaFirewall(name string, prefix string, firewallIp string) object => {
  name: name
  properties: {
    addressPrefix: prefix
    nextHopType: 'VirtualAppliance'
    nextHopIpAddress: firewallIp
  }
}

resource rtApp 'Microsoft.Network/routeTables@2024-05-01' = {
  name: 'rt-app'
  location: location
  tags: tags
  properties: {
    disableBgpRoutePropagation: true
    routes: [
      viaFirewall('udr-app-default', '0.0.0.0/0', fwPrivateIp)
      viaFirewall('udr-app-to-data', '10.11.2.0/24', fwPrivateIp)
    ]
  }
}

resource rtData 'Microsoft.Network/routeTables@2024-05-01' = {
  name: 'rt-data'
  location: location
  tags: tags
  properties: {
    disableBgpRoutePropagation: true
    routes: [
      viaFirewall('udr-data-default', '0.0.0.0/0', fwPrivateIp)
      viaFirewall('udr-data-to-app', '10.11.1.0/24', fwPrivateIp)
    ]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: vnetName
}

resource snetApp 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' = {
  parent: vnet
  name: 'snet-app'
  properties: {
    addressPrefix: '10.11.1.0/24'
    networkSecurityGroup: { id: nsgAppId }
    routeTable: { id: rtApp.id }
  }
}

resource snetData 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' = {
  parent: vnet
  name: 'snet-data'
  properties: {
    addressPrefix: '10.11.2.0/24'
    networkSecurityGroup: { id: nsgDataId }
    routeTable: { id: rtData.id }
  }
  // Parallel subnet writes on one VNet fail with AnotherOperationInProgress.
  dependsOn: [snetApp]
}

output snetAppId string = snetApp.id
output snetDataId string = snetData.id
