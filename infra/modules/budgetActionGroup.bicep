// Email-only Action Group, used for both budget and security alerts.
import { tags } from 'shared.bicep'

param name string

@description('Recipients; never committed (see scripts/deploy.ps1, BLOGBERT_ALERT_EMAILS).')
@minLength(1)
param emails string[]

@maxLength(12)
param shortName string

resource actionGroup 'Microsoft.Insights/actionGroups@2023-01-01' = {
  name: name
  location: 'Global'
  tags: tags
  properties: {
    enabled: true
    groupShortName: shortName
    emailReceivers: [
      for (email, i) in emails: {
        name: 'email-${i}'
        emailAddress: email
        useCommonAlertSchema: true
      }
    ]
  }
}

output id string = actionGroup.id
