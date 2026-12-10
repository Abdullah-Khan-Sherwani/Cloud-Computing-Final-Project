// Phase 2 (Tasks 12 and 6): Sentinel, detections, email alert and the SOAR playbook.
// Deploy only after firewall traffic has created the AZFW* tables.
import { tags, keyVaultName, workspaceName, keyVaultSecretsUserRoleGuid } from 'modules/shared.bicep'

param location string = resourceGroup().location

@description('Object ID of this tenant\'s "Azure Security Insights" service principal: az ad sp show --id 98785600-1bb7-4fb9-b9fa-19afe2c8a360 --query id -o tsv. Empty skips the Automation Rule.')
param sentinelServicePrincipalObjectId string = ''

@description('The playbook changes nsg-data only when true. Redeploy with false to disarm.')
param soarArmed bool = false

param enableAbuseIpdbEnrichment bool = false

@description('Security alert recipients; deploy.ps1 passes BLOGBERT_ALERT_EMAILS.')
@minLength(1)
param alertEmails string[]

@description('Illustrative public IOC looked up when enrichment is on.')
param enrichmentCanaryIp string = '118.25.6.39'

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: workspaceName
}

resource nsgData 'Microsoft.Network/networkSecurityGroups@2024-05-01' existing = {
  name: 'nsg-data'
}

// ---- Sentinel ----

resource sentinelSolution 'Microsoft.OperationsManagement/solutions@2015-11-01-preview' = {
  name: 'SecurityInsights(${law.name})'
  location: location
  tags: tags
  plan: {
    name: 'SecurityInsights(${law.name})'
    publisher: 'Microsoft'
    product: 'OMSGallery/SecurityInsights'
    promotionCode: ''
  }
  properties: {
    workspaceResourceId: law.id
  }
}

resource sentinel 'Microsoft.SecurityInsights/onboardingStates@2024-03-01' = {
  name: 'default'
  scope: law
  properties: {}
  dependsOn: [sentinelSolution]
}

module activityLog 'modules/activityLog.bicep' = {
  name: 'blogbert-activity-log'
  scope: subscription()
  params: {
    workspaceId: law.id
  }
}

var rawDbRuleGuid = guid(law.id, 'BlogBERT-NRT-RawDB-Bypass')

var nrtRules = [
  {
    id: rawDbRuleGuid
    name: 'BlogBERT-NRT-RawDB-Bypass'
    severity: 'High'
    tactic: 'LateralMovement'
    technique: 'T1210'
    query: '''
AZFWNetworkRule
| where Action == "Deny"
  and Rule == "deny-raw-db-bypass"
  and SourceIp == "10.11.1.4"
  and DestinationIp == "10.11.2.4"
  and DestinationPort == 5432
| project TimeGenerated, SourceIp, DestinationIp, DestinationPort, Protocol, Rule, Policy
'''
  }
  {
    id: guid(law.id, 'BlogBERT-NRT-Exfil-Blocked')
    name: 'BlogBERT-NRT-Exfil-Blocked'
    severity: 'Medium'
    tactic: 'Exfiltration'
    technique: 'T1041'
    query: '''
AZFWApplicationRule
| where Action == "Deny" and Rule == "deny-exfil-fqdns"
| project TimeGenerated, SourceIp, Fqdn, Protocol, Rule, Policy
'''
  }
]

resource analyticsRules 'Microsoft.SecurityInsights/alertRules@2024-01-01-preview' = [
  for rule in nrtRules: {
    name: rule.id
    scope: law
    kind: 'NRT'
    properties: {
      displayName: rule.name
      enabled: true
      severity: rule.severity
      query: rule.query
      tactics: [rule.tactic]
      techniques: [rule.technique]
      suppressionEnabled: false
      suppressionDuration: 'PT1H'
      entityMappings: [
        {
          entityType: 'IP'
          fieldMappings: [{ identifier: 'Address', columnName: 'SourceIp' }]
        }
      ]
      incidentConfiguration: {
        createIncident: true
        groupingConfiguration: {
          enabled: false
          reopenClosedIncident: false
          lookbackDuration: 'PT5H'
          matchingMethod: 'AllEntities'
        }
      }
    }
    dependsOn: [sentinel]
  }
]

// ---- Email alert ----

module securityActionGroup 'modules/budgetActionGroup.bicep' = {
  name: 'security-action-group'
  params: {
    name: 'ag-blogbert-sec-email'
    shortName: 'bbsecurity'
    emails: alertEmails
  }
}

resource firewallDenyAlert 'Microsoft.Insights/scheduledQueryRules@2023-12-01' = {
  name: 'alert-blogbert-fw-deny'
  location: location
  tags: tags
  properties: {
    displayName: 'alert-blogbert-fw-deny'
    enabled: true
    severity: 2
    scopes: [law.id]
    evaluationFrequency: 'PT5M'
    windowSize: 'PT5M'
    autoMitigate: false
    criteria: {
      allOf: [
        {
          query: 'AZFWNetworkRule | where Action == "Deny"'
          timeAggregation: 'Count'
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            numberOfEvaluationPeriods: 1
            minFailingPeriodsToAlert: 1
          }
        }
      ]
    }
    actions: {
      actionGroups: [securityActionGroup.outputs.id]
    }
  }
}

// Azure Advisor: an Azure incident in this region should reach the operator, not only the portal.
resource serviceHealthAlert 'Microsoft.Insights/activityLogAlerts@2020-10-01' = {
  name: 'alert-blogbert-service-health'
  location: 'Global'
  tags: tags
  properties: {
    enabled: true
    scopes: [subscription().id]
    condition: {
      allOf: [
        { field: 'category', equals: 'ServiceHealth' }
      ]
    }
    actions: {
      actionGroups: [{ actionGroupId: securityActionGroup.outputs.id }]
    }
  }
}

// ---- Optional AbuseIPDB secret ----
// The project vault comes from main.bicep. The operator adds `abuseipdb-api-key` by hand (it never
// passes through a template) before deploying with enableAbuseIpdbEnrichment=true.

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName(resourceGroup().id)
}

// ---- SOAR ----

resource sentinelConnection 'Microsoft.Web/connections@2016-06-01' = {
  name: 'azuresentinel-la-blogbert-soar'
  location: location
  tags: tags
  properties: {
    displayName: 'Microsoft Sentinel (managed identity)'
    api: {
      id: subscriptionResourceId('Microsoft.Web/locations/managedApis', location, 'azuresentinel')
    }
    // Selects managed-identity auth; missing from the published type.
    #disable-next-line BCP037
    parameterValueType: 'Alternative'
  }
}

resource playbook 'Microsoft.Logic/workflows@2019-05-01' = {
  name: 'la-blogbert-soar'
  location: location
  tags: tags
  identity: { type: 'SystemAssigned' }
  properties: {
    state: 'Enabled'
    definition: loadJsonContent('modules/soar-playbook.json')
    parameters: {
      '$connections': {
        value: {
          azuresentinel: {
            connectionId: sentinelConnection.id
            connectionName: sentinelConnection.name
            id: sentinelConnection.properties.api.id
            connectionProperties: { authentication: { type: 'ManagedServiceIdentity' } }
          }
        }
      }
      armed: { value: soarArmed }
      nrtRuleGuid: { value: rawDbRuleGuid }
      circuitBreakerRuleUri: { value: '${environment().resourceManager}${skip(nsgData.id, 1)}/securityRules/Deny-SOAR-Vault-CircuitBreaker?api-version=2024-05-01' }
      armAudience: { value: environment().resourceManager }
      enableAbuseIpdbEnrichment: { value: enableAbuseIpdbEnrichment }
      abuseIpdbSecretUri: { value: enableAbuseIpdbEnrichment ? '${keyVault.properties.vaultUri}secrets/abuseipdb-api-key?api-version=7.4' : '' }
      enrichmentCanaryIp: { value: enrichmentCanaryIp }
    }
  }
}

// Defender for Cloud: playbook run history in Log Analytics outlives the Logic App (and a rebuild).
resource playbookDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-la-blogbert-soar'
  scope: playbook
  properties: {
    workspaceId: law.id
    logs: [{ category: 'WorkflowRuntime', enabled: true }]
  }
}

// ---- Permissions ----

var sentinelResponderRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '3e150937-b8fe-4cfb-8069-0eaf05ecd056')
var automationContributorRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'f4c81013-99ee-4d62-a7ee-b3f1f648599a')
var keyVaultSecretsUserRole = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserRoleGuid)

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

resource playbookNsgWrite 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(nsgData.id, playbook.id, nsgRuleWriterRole.id)
  scope: nsgData
  properties: {
    roleDefinitionId: nsgRuleWriterRole.id
    principalId: playbook.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

resource playbookResponder 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(law.id, playbook.id, sentinelResponderRole)
  scope: law
  properties: {
    roleDefinitionId: sentinelResponderRole
    principalId: playbook.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

resource abuseIpdbSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' existing = {
  parent: keyVault
  name: 'abuseipdb-api-key'
}

// Only that one secret: the vault also holds the operator token and the TLS key.
resource playbookSecretRead 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (enableAbuseIpdbEnrichment) {
  name: guid(abuseIpdbSecret.id, playbook.id, keyVaultSecretsUserRole)
  scope: abuseIpdbSecret
  properties: {
    roleDefinitionId: keyVaultSecretsUserRole
    principalId: playbook.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

var wireAutomation = !empty(sentinelServicePrincipalObjectId)

resource sentinelRunsPlaybooks 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (wireAutomation) {
  name: guid(resourceGroup().id, sentinelServicePrincipalObjectId, automationContributorRole)
  properties: {
    roleDefinitionId: automationContributorRole
    principalId: sentinelServicePrincipalObjectId
    principalType: 'ServicePrincipal'
  }
}

resource automationRule 'Microsoft.SecurityInsights/automationRules@2024-03-01' = if (wireAutomation) {
  name: guid(law.id, 'run-la-blogbert-soar')
  scope: law
  properties: {
    displayName: 'Run la-blogbert-soar on raw DB bypass'
    order: 1
    triggeringLogic: {
      isEnabled: true
      triggersOn: 'Incidents'
      triggersWhen: 'Created'
      conditions: [
        {
          conditionType: 'Property'
          conditionProperties: {
            propertyName: 'IncidentRelatedAnalyticRuleIds'
            operator: 'Contains'
            propertyValues: [analyticsRules[0].id]
          }
        }
      ]
    }
    actions: [
      {
        order: 1
        actionType: 'RunPlaybook'
        actionConfiguration: {
          tenantId: tenant().tenantId
          logicAppResourceId: playbook.id
        }
      }
    ]
  }
  dependsOn: [sentinelRunsPlaybooks, playbookNsgWrite, playbookResponder]
}

output automationRuleDeployed bool = wireAutomation
output playbookId string = playbook.id
