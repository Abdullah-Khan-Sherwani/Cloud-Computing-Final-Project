// Key Vault for the operator token and the TLS certificate (Tasks 11 and 12 hardening).
// Purge protection stays off so teardown.ps1 can purge it and a rebuild can reuse the name.
import { tags, keyVaultSecretsUserRoleGuid } from 'shared.bicep'

param location string
param name string
param lawId string

@description('vm-app-01 managed identity: reads secrets at boot.')
param appPrincipalId string

@description('Public IPs allowed to the data plane: the firewall egress (vm-app-01 at boot) and the operator.')
param allowedIps string[]

resource vault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    sku: { family: 'A', name: 'standard' }
    tenantId: tenant().tenantId
    enableRbacAuthorization: true
    softDeleteRetentionInDays: 7
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
      ipRules: [for ip in allowedIps: { value: ip }]
    }
  }
}

var secretsUserRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserRoleGuid)
var secretsOfficerRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7')
var certificatesOfficerRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'a4417e6f-fecd-4de8-b567-7b0420556985')

// Vault scope: the secrets do not exist at deploy time. The vault holds only BlogBERT secrets.
resource appSecretsUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(vault.id, appPrincipalId, secretsUserRole)
  scope: vault
  properties: {
    roleDefinitionId: secretsUserRole
    principalId: appPrincipalId
    principalType: 'ServicePrincipal'
  }
}

// The deploying operator writes the token and creates the certificate (scripts/set-vault-secrets.ps1).
resource operatorRoles 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for role in [secretsOfficerRole, certificatesOfficerRole]: {
    name: guid(vault.id, deployer().objectId, role)
    scope: vault
    properties: {
      roleDefinitionId: role
      principalId: deployer().objectId
      principalType: 'User'
    }
  }
]

// Every secret read (including vm-app-01's at boot) lands in law-blogbert-sec.
resource vaultAudit 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-kv-law'
  scope: vault
  properties: {
    workspaceId: lawId
    logs: [{ categoryGroup: 'audit', enabled: true }]
  }
}

output vaultUri string = vault.properties.vaultUri
