// Firewall Basic, its policy and IP Groups, Log Analytics and firewall diagnostics.
import { tags, workspaceName } from 'shared.bicep'

param location string
param firewallSubnetId string
param firewallMgmtSubnetId string

@description('Presenter public IP as a /32.')
param operatorIpCidr string

@description('vm-app-01 reads its secrets from this vault at boot.')
param keyVaultName string

var sentinelCidr = '198.51.100.254/32'
var appVmIp = '10.11.1.4'
var dataVmIp = '10.11.2.4'

var ipGroupDefs = [
  { name: 'ipg-demo-clients', addresses: union([sentinelCidr], [operatorIpCidr]) }
  // Starts without the operator so the live before/after Partner API test has a "before".
  { name: 'ipg-trusted-partners', addresses: [sentinelCidr] }
  { name: 'ipg-admin-ips', addresses: union([sentinelCidr], [operatorIpCidr]) }
  // One named address set per tier; network and application rules use these, not raw CIDRs.
  { name: 'ipg-app-subnet', addresses: [sentinelCidr, '10.11.1.0/24'] }
  { name: 'ipg-data-subnet', addresses: [sentinelCidr, '10.11.2.0/24'] }
  { name: 'ipg-vnet', addresses: [sentinelCidr, '10.11.0.0/16'] }
  // Host-level groups for the rules that name a single VM.
  { name: 'ipg-vm-app-01', addresses: [sentinelCidr, '${appVmIp}/32'] }
  { name: 'ipg-vm-data-01', addresses: [sentinelCidr, '${dataVmIp}/32'] }
]

// IP Group writes lock the policy that uses them, so they go one at a time and before any rule group.
@batchSize(1)
resource ipGroups 'Microsoft.Network/ipGroups@2024-05-01' = [
  for def in ipGroupDefs: {
    name: def.name
    location: location
    tags: tags
    properties: {
      ipAddresses: def.addresses
    }
  }
]

resource pipIngress 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-afw-ingress'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource pipMgmt 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-afw-mgmt'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource policy 'Microsoft.Network/firewallPolicies@2024-05-01' = {
  name: 'afwp-blogbert'
  location: location
  tags: tags
  properties: {
    sku: { tier: 'Basic' }
    threatIntelMode: 'Alert'
  }
}

func dnatRule(name string, sourceIpGroupId string, publicIp string, port string, target string, targetPort string) object => {
  ruleType: 'NatRule'
  name: name
  ipProtocols: ['TCP']
  sourceIpGroups: [sourceIpGroupId]
  destinationAddresses: [publicIp]
  destinationPorts: [port]
  translatedAddress: target
  translatedPort: targetPort
}

var ipg = toObject(ipGroupDefs, def => def.name, def => resourceId('Microsoft.Network/ipGroups', def.name))
var toAnyAddress = { destinationAddresses: ['*'] }

func toIpGroup(id string) object => { destinationIpGroups: [id] }

func networkRule(name string, protocol string, sourceIpGroupId string, destination object, ports string[]) object => union(
  {
    ruleType: 'NetworkRule'
    name: name
    ipProtocols: [protocol]
    sourceIpGroups: [sourceIpGroupId]
    destinationPorts: ports
  },
  destination
)

func appRule(name string, sourceIpGroupId string, protocols array, fqdns string[]) object => {
  ruleType: 'ApplicationRule'
  name: name
  sourceIpGroups: [sourceIpGroupId]
  protocols: protocols
  targetFqdns: fqdns
}

func filterCollection(name string, priority int, action string, rules array) object => {
  ruleCollectionType: 'FirewallPolicyFilterRuleCollection'
  name: name
  priority: priority
  action: { type: action }
  rules: rules
}

var http = { protocolType: 'Http', port: 80 }
var https = { protocolType: 'Https', port: 443 }

resource rcgDnat 'Microsoft.Network/firewallPolicies/ruleCollectionGroups@2024-05-01' = {
  parent: policy
  name: 'rcg-dnat'
  properties: {
    priority: 100
    ruleCollections: [
      {
        ruleCollectionType: 'FirewallPolicyNatRuleCollection'
        name: 'rc-dnat'
        priority: 100
        action: { type: 'DNAT' }
        rules: [
          dnatRule('dnat-blogbert-ui', ipg['ipg-demo-clients'], pipIngress.properties.ipAddress, '80', appVmIp, '8080')
          dnatRule('dnat-blogbert-ui-https', ipg['ipg-demo-clients'], pipIngress.properties.ipAddress, '443', appVmIp, '443')
          dnatRule('dnat-partner-api', ipg['ipg-trusted-partners'], pipIngress.properties.ipAddress, '8443', appVmIp, '8443')
          dnatRule('dnat-app-ssh', ipg['ipg-admin-ips'], pipIngress.properties.ipAddress, '2222', appVmIp, '22')
          dnatRule('dnat-data-ssh', ipg['ipg-admin-ips'], pipIngress.properties.ipAddress, '2223', dataVmIp, '22')
        ]
      }
    ]
  }
  dependsOn: [ipGroups]
}

// Rule collection groups on one policy must be written one at a time.
resource rcgNetwork 'Microsoft.Network/firewallPolicies/ruleCollectionGroups@2024-05-01' = {
  parent: policy
  name: 'rcg-network'
  properties: {
    priority: 200
    ruleCollections: [
      filterCollection('rc-net-deny', 210, 'Deny', [
        networkRule('deny-raw-db-bypass', 'TCP', ipg['ipg-app-subnet'], toIpGroup(ipg['ipg-vm-data-01']), ['5432'])
        networkRule('deny-data-all-routed-egress', 'Any', ipg['ipg-data-subnet'], toAnyAddress, ['*'])
        networkRule('deny-insecure-protos', 'TCP', ipg['ipg-vnet'], toAnyAddress, ['21', '23', '445', '3389'])
      ])
      filterCollection('rc-net-allow', 220, 'Allow', [
        networkRule('allow-web-to-vault', 'TCP', ipg['ipg-vm-app-01'], toIpGroup(ipg['ipg-vm-data-01']), ['5000'])
        networkRule('allow-nsg-inbound-probe', 'TCP', ipg['ipg-vm-app-01'], toIpGroup(ipg['ipg-vm-data-01']), ['8081'])
      ])
    ]
  }
  dependsOn: [rcgDnat]
}

resource rcgApp 'Microsoft.Network/firewallPolicies/ruleCollectionGroups@2024-05-01' = {
  parent: policy
  name: 'rcg-app'
  properties: {
    priority: 300
    ruleCollections: [
      filterCollection('rc-app-deny', 300, 'Deny', [
        appRule('deny-exfil-fqdns', ipg['ipg-app-subnet'], [http, https], ['pastebin.com', 'httpbin.org', 'example.com'])
      ])
      filterCollection('rc-app-allow', 310, 'Allow', [
        appRule('allow-ubuntu-apt', ipg['ipg-app-subnet'], [http, https], ['*.ubuntu.com', 'security.ubuntu.com', 'azure.archive.ubuntu.com'])
        appRule('allow-approved-https', ipg['ipg-app-subnet'], [https], [
          'api.github.com'
          #disable-next-line no-hardcoded-env-urls
          'login.microsoftonline.com'
          #disable-next-line no-hardcoded-env-urls // an allow-listed FQDN, not a deployment endpoint
          'management.azure.com'
          'api.loganalytics.azure.com'
          'pypi.org'
          'files.pythonhosted.org'
        ])
        appRule('allow-key-vault', ipg['ipg-app-subnet'], [https], ['${keyVaultName}${environment().suffixes.keyvaultDns}'])
      ])
    ]
  }
  dependsOn: [rcgNetwork]
}

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: workspaceName
  location: location
  tags: tags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: 30
  }
}

resource firewall 'Microsoft.Network/azureFirewalls@2024-05-01' = {
  name: 'afw-blogbert'
  location: location
  tags: tags
  properties: {
    sku: { name: 'AZFW_VNet', tier: 'Basic' }
    firewallPolicy: { id: policy.id }
    ipConfigurations: [
      {
        name: 'ipconfig-ingress'
        properties: {
          subnet: { id: firewallSubnetId }
          publicIPAddress: { id: pipIngress.id }
        }
      }
    ]
    managementIpConfiguration: {
      name: 'ipconfig-mgmt'
      properties: {
        subnet: { id: firewallMgmtSubnetId }
        publicIPAddress: { id: pipMgmt.id }
      }
    }
  }
  dependsOn: [rcgApp]
}

resource firewallDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-afw-law'
  scope: firewall
  properties: {
    workspaceId: law.id
    logAnalyticsDestinationType: 'Dedicated'
    logs: [
      for category in ['AZFWNetworkRule', 'AZFWApplicationRule', 'AZFWNatRule', 'AZFWThreatIntel']: {
        category: category
        enabled: true
      }
    ]
  }
}

output fwPrivateIp string = firewall.properties.ipConfigurations[0].properties.privateIPAddress
output fwPublicIp string = pipIngress.properties.ipAddress
output lawId string = law.id
output lawCustomerId string = law.properties.customerId
output fwId string = firewall.id
