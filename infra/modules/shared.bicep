// Values that more than one deployment scope must agree on.

@export()
var tags = {
  project: 'blogbert-task11'
  owner: 'abdullah'
  environment: 'azure-demo'
}

@export()
var govResourceGroupName = 'rg-blogbert-gov'

@export()
var budgetActionGroupName = 'ag-blogbert-budget-email'

@export()
var alertEmails = [
  'redacted@example.com'
  'redacted@example.com'
]

@export()
@description('The project Key Vault name; the same in every rebuild of the resource group.')
func keyVaultName(resourceGroupId string) string => take('kv-blogbert-${uniqueString(resourceGroupId)}', 24)
