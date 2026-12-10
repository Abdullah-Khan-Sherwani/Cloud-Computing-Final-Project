// vm-app-01's read-only SOC view: Log Analytics Reader and Reader, never write. Names include the
// principal, so a recreated VM gets new assignments instead of RoleAssignmentUpdateNotPermitted.
param principalId string
param lawName string

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: lawName
}

var logAnalyticsReaderRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '73c42c96-874c-492b-b04d-ab87d138a893')
var readerRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'acdd72a7-3385-48ef-bd42-f606fba81ae7')

resource logReader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(law.id, principalId, logAnalyticsReaderRole)
  scope: law
  properties: {
    roleDefinitionId: logAnalyticsReaderRole
    principalId: principalId
    principalType: 'ServicePrincipal'
  }
}

resource rgReader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, principalId, readerRole)
  properties: {
    roleDefinitionId: readerRole
    principalId: principalId
    principalType: 'ServicePrincipal'
  }
}
