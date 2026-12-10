// Phase autostop (Task 18): a nightly Logic App deallocates the firewall and both VMs, so a forgotten
// session costs one evening at most. It does over REST what scripts/stop-demo.ps1 does with Az
// PowerShell. (Azure for Students cannot create an Automation account in any allowed region.)
import { tags } from 'modules/shared.bicep'

param location string = resourceGroup().location

resource firewall 'Microsoft.Network/azureFirewalls@2024-05-01' existing = {
  name: 'afw-blogbert'
}

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: 'law-blogbert-sec'
}

var vmNames = ['vm-app-01', 'vm-data-01']
var arm = environment().resourceManager
var msi = {
  type: 'ManagedServiceIdentity'
  audience: arm
}
var firewallUrl = '${arm}${substring(firewall.id, 1)}?api-version=2024-05-01'

resource stopper 'Microsoft.Logic/workflows@2019-05-01' = {
  name: 'la-blogbert-autostop'
  location: location
  tags: tags
  identity: { type: 'SystemAssigned' }
  properties: {
    state: 'Enabled'
    definition: {
      '$schema': 'https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#'
      contentVersion: '1.0.0.0'
      triggers: {
        Nightly: {
          type: 'Recurrence'
          recurrence: {
            frequency: 'Day'
            interval: 1
            // Without a startTime a Recurrence trigger fires the moment it is saved. A past start
            // makes the first run the next 02:00 PKT, so a deploy or redeploy never stops anything.
            startTime: '2026-12-01T02:00:00'
            timeZone: 'Pakistan Standard Time'
            schedule: { hours: ['2'], minutes: [0] }
          }
        }
      }
      actions: union(
        {
          Get_firewall: {
            type: 'Http'
            inputs: { method: 'GET', uri: firewallUrl, authentication: msi }
          }
          // Same as Deallocate() + Set-AzFirewall: drop the data and management IP configurations.
          Deallocate_firewall: {
            type: 'Http'
            runAfter: { Get_firewall: ['Succeeded'] }
            inputs: {
              method: 'PUT'
              uri: firewallUrl
              authentication: msi
              body: '@setProperty(body(\'Get_firewall\'), \'properties\', removeProperty(setProperty(body(\'Get_firewall\')?[\'properties\'], \'ipConfigurations\', json(\'[]\')), \'managementIpConfiguration\'))'
            }
          }
        },
        toObject(vmNames, vm => 'Deallocate_${replace(vm, '-', '_')}', vm => {
          type: 'Http'
          inputs: {
            method: 'POST'
            uri: '${arm}${substring(resourceId('Microsoft.Compute/virtualMachines', vm), 1)}/deallocate?api-version=2024-07-01'
            authentication: msi
          }
        })
      )
    }
  }
}

// A failed 02:00 run shows up in law-blogbert-sec (also the Defender Logic App logging recommendation).
resource stopperDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-la-blogbert-autostop'
  scope: stopper
  properties: {
    workspaceId: law.id
    logs: [{ category: 'WorkflowRuntime', enabled: true }]
  }
}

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
  name: guid(resourceGroup().id, stopper.id, stopperRole.id)
  properties: {
    roleDefinitionId: stopperRole.id
    principalId: stopper.identity.principalId
    principalType: 'ServicePrincipal'
  }
}
