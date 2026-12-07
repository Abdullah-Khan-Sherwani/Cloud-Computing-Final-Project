// Phase 3 (Task 18): RG budget and tag policy for rg-blogbert-sec.
import { govResourceGroupName, budgetActionGroupName } from 'modules/shared.bicep'

@description('First day of a month; Azure rejects a new budget that starts before the current month.')
param budgetStartDate string = '2026-12-01'

param budgetEndDate string = '2027-06-30'

@description('Set true only if ARM cannot tag the Firewall Policy resources and the policy blocks a redeploy.')
param exemptFirewallPolicies bool = false

resource budgetActionGroup 'Microsoft.Insights/actionGroups@2023-01-01' existing = {
  name: budgetActionGroupName
  scope: resourceGroup(govResourceGroupName)
}

resource budget 'Microsoft.Consumption/budgets@2023-11-01' = {
  name: 'budget-rg-blogbert-30'
  properties: {
    category: 'Cost'
    amount: 30
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: budgetStartDate
      endDate: budgetEndDate
    }
    notifications: toObject(
      [50, 80, 100],
      threshold => 'actual${threshold}',
      threshold => {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: threshold
        thresholdType: 'Actual'
        contactEmails: []
        contactGroups: [budgetActionGroup.id]
      }
    )
  }
}

resource requireProjectTag 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'policy-require-project-tag'
  properties: {
    displayName: 'Require the project tag on resources'
    policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', '871b6d14-10aa-478d-b590-94f262ecfa99')
    parameters: {
      tagName: {
        value: 'project'
      }
    }
    notScopes: exemptFirewallPolicies ? [resourceId('Microsoft.Network/firewallPolicies', 'afwp-blogbert')] : []
  }
}
