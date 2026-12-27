# area: checks
param([string] $Script)

$ErrorActionPreference = 'Stop'
$global:changes = @()
$global:state = @{
    environment = $false
    policies = @()
    variables = @{}
    group = $false
    identity = $false
    app = $false
    credential = $false
    principal = $false
    roles = @()
}

function az {
    $global:LASTEXITCODE = 0
    $command = "$($args[0]) $($args[1])"
    $json = switch ($command) {
        'account show' { @{ id = 'subscription'; tenantId = 'tenant' } }
        'appservice plan' { @(@{ name = 'shared-plan'; id = '/plan'; location = 'swedencentral' }) }
        'postgres flexible-server' { @(@{ name = 'shared-pg-123'; fullyQualifiedDomainName = 'server.example' }) }
        'monitor app-insights' { @{ connectionString = 'InstrumentationKey=example' } }
        'ad app' {
            switch ($args[2]) {
                'list' { if ($global:state.app) { @(@{ displayName = 'testapp-github-deploy'; appId = 'client' }) } else { @() } }
                'show' { @{ appId = 'client'; passwordCredentials = @(); keyCredentials = @() } }
                'create' { $global:state.app = $true; $global:changes += 'app'; @{ appId = 'client' } }
                'federated-credential' {
                    if ($args[3] -eq 'list') {
                        if ($global:state.credential) { @(@{ name = 'github-production'; issuer = 'https://token.actions.githubusercontent.com'; subject = 'repo:owner/repo:environment:production'; audiences = @('api://AzureADTokenExchange') }) } else { @() }
                    } else {
                        $body = Get-Content -Raw -LiteralPath ($args[([array]::IndexOf($args, '--parameters') + 1)].Substring(1)) | ConvertFrom-Json
                        if ($body.subject -cne 'repo:owner/repo:environment:production') { throw 'Wrong federation subject' }
                        if (-not $global:state.environment -or @($global:state.policies | Where-Object { $_.type -ne 'tag' }).Count -gt 0) { throw 'Federation preceded environment restrictions' }
                        $global:state.credential = $true
                        $global:changes += 'credential'
                        @{}
                    }
                }
            }
        }
        'group list' { if ($global:state.group) { @(@{ name = 'testapp-rg'; id = '/group'; location = 'swedencentral'; tags = @{ app = 'testapp' } }) } else { @() } }
        'group create' { $global:state.group = $true; $global:changes += 'group'; @{} }
        'identity list' { if ($global:state.identity) { @(@{ name = 'testapp-id' }) } else { @() } }
        'identity create' { $global:state.identity = $true; $global:changes += 'identity'; @{} }
        'ad sp' {
            if ($args[2] -eq 'list') { if ($global:state.principal) { @(@{ id = 'principal' }) } else { @() } }
            else { $global:state.principal = $true; $global:changes += 'principal'; @{ id = 'principal' } }
        }
        'role assignment' {
            $scope = $args[([array]::IndexOf($args, '--scope') + 1)]
            if ($args[2] -eq 'list') { @($global:state.roles | Where-Object { $_.scope -eq $scope }) }
            else {
                $role = $args[([array]::IndexOf($args, '--role') + 1)]
                $global:state.roles += @{ roleDefinitionName = $role; scope = $scope }
                $global:changes += "role:$role"
                @{}
            }
        }
        default { throw "Unexpected az command: $args" }
    }
    if ($args -contains 'json') {
        if ($null -eq $json) { $json = @() }
        ConvertTo-Json -InputObject $json -Depth 20 -Compress
    }
}

function gh {
    $global:LASTEXITCODE = 0
    $endpoint = @($args | Where-Object { $_ -like 'repos/*' })[0]
    if ($args -contains '--method') {
        $method = $args[([array]::IndexOf($args, '--method') + 1)]
        $body = if ($args -contains '--input') { Get-Content -Raw -LiteralPath $args[([array]::IndexOf($args, '--input') + 1)] | ConvertFrom-Json } else { $null }
        $global:changes += "$method $endpoint"
        if ($endpoint -eq 'repos/owner/repo/environments/production') { $global:state.environment = $true }
        elseif ($endpoint -like '*/deployment-branch-policies' -and $method -eq 'POST') { $global:state.policies += @{ id = 1; name = $body.name; type = $body.type } }
        elseif ($endpoint -like '*/variables' -and $method -eq 'POST') { $global:state.variables[$body.name] = $body.value }
        else { throw "Unexpected gh write: $method $endpoint" }
    } else {
        $json = switch -Wildcard ($endpoint) {
            '*/environments?*' {
                $envs = if ($global:state.environment) { @(@{ name = 'production'; deployment_branch_policy = @{ protected_branches = $false; custom_branch_policies = $true } }) } else { @() }
                @(@{ environments = $envs })
            }
            '*/deployment-branch-policies?*' { @(@{ branch_policies = @($global:state.policies) }) }
            '*/variables?*' { @(@{ variables = @($global:state.variables.Keys | ForEach-Object { @{ name = $_; value = $global:state.variables[$_] } }) }) }
            default { throw "Unexpected gh read: $endpoint" }
        }
        ConvertTo-Json -InputObject $json -Depth 20 -Compress
    }
}

$preview = & $Script -App testapp -Repo owner/repo -SharedPrefix shared 6>&1 | Out-String
if ($preview -notmatch 'Dry run' -or $global:changes.Count -ne 0) { throw 'Dry run changed resources' }
& $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
if ($global:state.variables.Count -ne 10 -or $global:state.variables.DATABASE_NAME -ne 'testapp') { throw 'Missing deployment variables' }
if ($global:state.roles.Count -ne 2 -or $global:state.policies.Count -ne 1) { throw 'Wrong roles or policies' }
$global:changes = @()
& $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
if ($global:changes.Count -ne 0) { throw "Second run changed resources: $($global:changes -join ', ')" }
Write-Host 'Azure app setup dry run and repeat run passed'
