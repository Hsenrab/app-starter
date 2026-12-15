param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-z][a-z0-9-]{0,28}[a-z0-9]$')]
    [string] $NamePrefix,
    [Parameter(Mandatory = $true)]
    [string] $AlertEmail,
    [string] $Location = 'swedencentral',
    [int] $BudgetAmount = 100,
    [switch] $Apply
)

$ErrorActionPreference = 'Stop'
if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw 'Azure CLI (az) is required.'
}
if ($BudgetAmount -le 0) {
    throw 'BudgetAmount must be greater than zero.'
}

$resourceGroup = "$NamePrefix-shared-rg"
$template = Join-Path $PSScriptRoot 'main.bicep'
if (-not $Apply) {
    Write-Host "Dry run: create or update resource group $resourceGroup in $Location."
    Write-Host "Dry run: deploy $template with prefix $NamePrefix, budget $BudgetAmount and alert $AlertEmail."
    Write-Host 'The signed-in Azure CLI user will be the PostgreSQL Entra administrator. Use -Apply to make changes.'
    return
}

$account = az account show --output json
if ($LASTEXITCODE -ne 0) { throw 'Could not read the Azure account. Run az login first.' }
$account = $account | ConvertFrom-Json
if ($account.user.type -ne 'user') { throw 'Sign in to Azure CLI as a user, not a service principal.' }
$user = az ad signed-in-user show --output json
if ($LASTEXITCODE -ne 0) { throw 'Could not read the signed-in Entra user.' }
$user = $user | ConvertFrom-Json
if (-not $user.id -or -not $user.userPrincipalName) { throw 'The signed-in user has no object ID or user principal name.' }

az group create --name $resourceGroup --location $Location --tags app=shared --output none
if ($LASTEXITCODE -ne 0) { throw 'Resource group creation failed.' }
az deployment group create --resource-group $resourceGroup --template-file $template `
    --parameters "namePrefix=$NamePrefix" "location=$Location" "alertEmail=$AlertEmail" `
    "administratorName=$($user.userPrincipalName)" "administratorObjectId=$($user.id)" `
    "budgetAmount=$BudgetAmount"
if ($LASTEXITCODE -ne 0) { throw 'Shared infrastructure deployment failed.' }
