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
var workspaceName = 'law-blogbert-sec'

@export()
@description('Created by modules/compute.bicep; other templates reference them by these names.')
var vmNames = { app: 'vm-app-01', data: 'vm-data-01' }

@export()
var keyVaultSecretsUserRoleGuid = '4633458b-17de-408a-b874-0445c86b69e6'

@export()
@description('The project Key Vault name; the same in every rebuild of the resource group.')
func keyVaultName(resourceGroupId string) string => take('kv-blogbert-${uniqueString(resourceGroupId)}', 24)
