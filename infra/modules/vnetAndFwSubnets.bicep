// VNet (single owner), firewall subnets, ASGs and workload NSGs.
import { tags } from 'shared.bicep'

param location string
param enablePaidDdosPlan bool = false

resource ddosPlan 'Microsoft.Network/ddosProtectionPlans@2024-05-01' = if (enablePaidDdosPlan) {
  name: 'ddos-blogbert'
  location: location
  tags: tags
}

// No `subnets` property on purpose: omitting it keeps existing subnets on redeploy,
// so every subnet is a child resource.
resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-blogbert-ea'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: ['10.11.0.0/16']
    }
    enableDdosProtection: enablePaidDdosPlan
    ddosProtectionPlan: enablePaidDdosPlan ? { id: ddosPlan.id } : null
  }

  resource firewallSubnet 'subnets' = {
    name: 'AzureFirewallSubnet'
    properties: {
      addressPrefix: '10.11.0.0/26'
    }
  }

  resource firewallMgmtSubnet 'subnets' = {
    name: 'AzureFirewallManagementSubnet'
    properties: {
      addressPrefix: '10.11.0.64/26'
    }
    dependsOn: [firewallSubnet]
  }
}

resource asgWeb 'Microsoft.Network/applicationSecurityGroups@2024-05-01' = {
  name: 'asg-blogbert-web'
  location: location
  tags: tags
}

resource asgVault 'Microsoft.Network/applicationSecurityGroups@2024-05-01' = {
  name: 'asg-blogbert-vault'
  location: location
  tags: tags
}

var firewallSubnetPrefix = '10.11.0.0/26'
var web = [{ id: asgWeb.id }]
var vault = [{ id: asgVault.id }]
var fromFirewall = { sourceAddressPrefix: firewallSubnetPrefix }
var fromWeb = { sourceApplicationSecurityGroups: web }
var fromVault = { sourceApplicationSecurityGroups: vault }
var toWeb = { destinationApplicationSecurityGroups: web }
var toVault = { destinationApplicationSecurityGroups: vault }
var toInternet = { destinationAddressPrefix: 'Internet' }
var toAny = { destinationAddressPrefix: '*' }

func rule(name string, priority int, direction string, access string, source object, destination object, ports string[]) object => {
  name: name
  properties: union(
    {
      priority: priority
      direction: direction
      access: access
      protocol: 'Tcp'
      sourcePortRange: '*'
    },
    source,
    destination,
    length(ports) == 1 ? { destinationPortRange: ports[0] } : { destinationPortRanges: ports }
  )
}

func denyAll(direction string) object => {
  name: 'Deny-All-${direction}'
  properties: {
    priority: 4096
    direction: direction
    access: 'Deny'
    protocol: '*'
    sourceAddressPrefix: '*'
    sourcePortRange: '*'
    destinationAddressPrefix: '*'
    destinationPortRange: '*'
  }
}

var unsafePorts = ['21', '22', '23', '445', '3389']

resource nsgApp 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-app'
  location: location
  tags: tags
  properties: {
    securityRules: [
      rule('Allow-AzFw-DNAT-To-Web', 200, 'Inbound', 'Allow', fromFirewall, toWeb, ['8080', '8443', '443'])
      rule('Allow-AzFw-Operator-SSH', 210, 'Inbound', 'Allow', fromFirewall, toWeb, ['22'])
      denyAll('Inbound')
      rule('Allow-Web-To-Vault-Inspected', 200, 'Outbound', 'Allow', fromWeb, toVault, ['5000', '5432', '8081'])
      rule('Allow-Web-Egress-Via-Fw', 210, 'Outbound', 'Allow', fromWeb, toInternet, ['80', '443'])
      rule('Deny-Unsafe-Lateral-And-Cleartext', 400, 'Outbound', 'Deny', fromWeb, toAny, unsafePorts)
      denyAll('Outbound')
    ]
  }
}

// Priority 110 is left free for the SOAR circuit breaker; redeploying this NSG lifts it.
resource nsgData 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-data'
  location: location
  tags: tags
  properties: {
    securityRules: [
      rule('Allow-Web-To-Vault', 200, 'Inbound', 'Allow', fromWeb, toVault, ['5000'])
      rule('Allow-AzFw-Operator-SSH', 210, 'Inbound', 'Allow', fromFirewall, toVault, ['22'])
      rule('Deny-NSG-Inbound-Test-8081', 400, 'Inbound', 'Deny', fromWeb, toVault, ['8081'])
      rule('Deny-RawDB-Inbound', 410, 'Inbound', 'Deny', { sourceAddressPrefix: '10.11.1.0/24' }, { destinationAddressPrefix: '10.11.2.0/24' }, ['5432'])
      denyAll('Inbound')
      rule('Allow-Vault-Egress-To-Fw-Trap', 200, 'Outbound', 'Allow', fromVault, toInternet, ['80', '443'])
      rule('Deny-Vault-Unsafe-Outbound', 400, 'Outbound', 'Deny', fromVault, toAny, unsafePorts)
      denyAll('Outbound')
    ]
  }
}

output vnetName string = vnet.name
output vnetId string = vnet.id
output firewallSubnetId string = vnet::firewallSubnet.id
output firewallMgmtSubnetId string = vnet::firewallMgmtSubnet.id
output asgWebId string = asgWeb.id
output asgVaultId string = asgVault.id
output nsgAppId string = nsgApp.id
output nsgDataId string = nsgData.id
