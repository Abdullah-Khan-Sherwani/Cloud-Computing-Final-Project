// What la-blogbert-autostop may do. A module so the assignment name can include the Logic App's
// principal: a recreated Logic App then gets a new assignment instead of RoleAssignmentUpdateNotPermitted.
param principalId string

// Only what the stop needs: read and rewrite the firewall (which re-references its policy) and
// deallocate the VMs, plus the operation reads the HTTP actions poll.
resource stopperRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(resourceGroup().id, 'blogbert-autostop')
  properties: {
    roleName: 'BlogBERT auto-stop (${resourceGroup().name})'
    description: 'Deallocate the BlogBERT firewall and VMs.'
    type: 'CustomRole'
    assignableScopes: [resourceGroup().id]
    permissions: [
      {
        actions: [
          'Microsoft.Network/azureFirewalls/read'
          'Microsoft.Network/azureFirewalls/write'
          'Microsoft.Network/firewallPolicies/read'
          'Microsoft.Network/firewallPolicies/join/action'
          'Microsoft.Network/locations/operations/read'
          'Microsoft.Compute/virtualMachines/read'
          'Microsoft.Compute/virtualMachines/deallocate/action'
          'Microsoft.Compute/locations/operations/read'
        ]
      }
    ]
  }
}

resource stopperAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, principalId, stopperRole.id)
  properties: {
    roleDefinitionId: stopperRole.id
    principalId: principalId
    principalType: 'ServicePrincipal'
  }
}
