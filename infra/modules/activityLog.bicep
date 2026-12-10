// Subscription Activity log into the Sentinel workspace (feeds the Azure Activity connector).
// Records who changed what, including the SOAR playbook's own NSG write.
targetScope = 'subscription'

param workspaceId string

resource activityToWorkspace 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-activity-law-blogbert'
  properties: {
    workspaceId: workspaceId
    logs: [
      for category in ['Administrative', 'Security', 'ServiceHealth', 'Alert', 'Recommendation', 'Policy', 'Autoscale', 'ResourceHealth']: {
        category: category
        enabled: true
      }
    ]
  }
}
