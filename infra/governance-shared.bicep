// Phase 0: durable governance that survives rebuilds of rg-blogbert-sec.
targetScope = 'subscription'

import { tags, govResourceGroupName, budgetActionGroupName } from 'modules/shared.bicep'

param location string = 'eastasia'

@description('First day of a month; Azure rejects a new budget that starts before the current month.')
param budgetStartDate string = '2026-12-01'

param budgetEndDate string = '2027-06-30'

@description('Budget alert recipients; deploy.ps1 passes BLOGBERT_ALERT_EMAILS.')
@minLength(1)
param alertEmails string[]

resource govRg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: govResourceGroupName
  location: location
  tags: tags
}

module actionGroup 'modules/budgetActionGroup.bicep' = {
  name: 'budget-action-group'
  scope: govRg
  params: {
    name: budgetActionGroupName
    shortName: 'bbbudget'
    emails: alertEmails
  }
}

resource budget 'Microsoft.Consumption/budgets@2023-11-01' = {
  name: 'budget-sub-blogbert-50'
  properties: {
    category: 'Cost'
    amount: 50
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: budgetStartDate
      endDate: budgetEndDate
    }
    notifications: toObject(
      [30, 50, 60, 80, 100],
      threshold => 'actual${threshold}',
      threshold => {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: threshold
        thresholdType: 'Actual'
        contactEmails: []
        contactGroups: [actionGroup.outputs.id]
      }
    )
  }
}
