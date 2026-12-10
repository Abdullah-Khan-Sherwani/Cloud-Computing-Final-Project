// What la-blogbert-soar may do. A module so the assignment names can include the playbook's principal:
// a recreated Logic App then gets new assignments instead of RoleAssignmentUpdateNotPermitted.
import { keyVaultSecretsUserRoleGuid } from 'shared.bicep'

param principalId string
param workspaceName string
param nsgName string
param keyVaultName string

@description('Grant read on the abuseipdb-api-key secret (enrichment on).')
param readAbuseIpdbSecret bool

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: workspaceName
}

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' existing = {
  name: nsgName
}

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

resource abuseIpdbSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' existing = {
  parent: keyVault
  name: 'abuseipdb-api-key'
}

var sentinelResponderRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '3e150937-b8fe-4cfb-8069-0eaf05ecd056')
var secretsUserRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserRoleGuid)

resource nsgRuleWriterRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(resourceGroup().id, 'blogbert-nsg-rule-writer')
  properties: {
    roleName: 'BlogBERT NSG Rule Writer (${uniqueString(resourceGroup().id)})'
    description: 'Read an NSG and write its security rules.'
    assignableScopes: [resourceGroup().id]
    permissions: [
      {
        actions: [
          'Microsoft.Network/networkSecurityGroups/read'
          'Microsoft.Network/networkSecurityGroups/securityRules/read'
          'Microsoft.Network/networkSecurityGroups/securityRules/write'
        ]
      }
    ]
  }
}

resource nsgWrite 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(nsg.id, principalId, nsgRuleWriterRole.id)
  scope: nsg
  properties: {
    roleDefinitionId: nsgRuleWriterRole.id
    principalId: principalId
    principalType: 'ServicePrincipal'
  }
}

resource responder 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(law.id, principalId, sentinelResponderRole)
  scope: law
  properties: {
    roleDefinitionId: sentinelResponderRole
    principalId: principalId
    principalType: 'ServicePrincipal'
  }
}

// Only that one secret: the vault also holds the operator token and the TLS key.
resource secretRead 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (readAbuseIpdbSecret) {
  name: guid(abuseIpdbSecret.id, principalId, secretsUserRole)
  scope: abuseIpdbSecret
  properties: {
    roleDefinitionId: secretsUserRole
    principalId: principalId
    principalType: 'ServicePrincipal'
  }
}
