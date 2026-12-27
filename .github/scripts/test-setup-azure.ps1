# area: checks
param([string] $Script)

$ErrorActionPreference = 'Stop'
$global:changes = @()
$global:calls = 0
$global:answer = 'yes'
$global:failCommand = ''
$global:badCredential = $false
$global:storedCredential = $false
$global:state = @{
    environment = $false
    policies = @()
    variables = @{}
    group = $false
    identity = $false
    app = $false
    credential = $false
    principal = $false
    planRole = $false
    roles = @()
}

function Read-Host { return $global:answer }

function az {
    $global:calls++
    $global:LASTEXITCODE = 0
    $command = "$($args[0]) $($args[1])"
    if ($command -eq $global:failCommand) { $global:LASTEXITCODE = 1; return }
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
                        if ($global:state.credential) {
                            $subject = if ($global:badCredential) { 'repo:owner/repo:ref:refs/heads/main' } else { 'repo:owner/repo:environment:production' }
                            @(@{ name = 'github-production'; issuer = 'https://token.actions.githubusercontent.com'; subject = $subject; audiences = @('api://AzureADTokenExchange') })
                        } else { @() }
                    } else {
                        $body = Get-Content -Raw -LiteralPath $args[([array]::IndexOf($args, '--parameters') + 1)] | ConvertFrom-Json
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
            elseif ($args[2] -eq 'show') {
                $passwords = if ($global:storedCredential) { @(@{ keyId = 'unexpected' }) } else { @() }
                @{ id = 'principal'; passwordCredentials = $passwords; keyCredentials = @() }
            }
            else { $global:state.principal = $true; $global:changes += 'principal'; @{ id = 'principal' } }
        }
        'role assignment' {
            $scope = if ($args -contains '--scope') { $args[([array]::IndexOf($args, '--scope') + 1)] } else { '' }
            if ($args[2] -eq 'list') {
                if ($args -contains '--all') { @($global:state.roles) }
                else { @($global:state.roles | Where-Object { $_.scope -eq $scope }) }
            }
            else {
                $role = $args[([array]::IndexOf($args, '--role') + 1)]
                $global:state.roles += @{ id = "$scope/$role"; roleDefinitionName = $role; scope = $scope }
                $global:changes += "role:$role"
                @{}
            }
        }
        'role definition' {
            if ($args[2] -eq 'list') {
                if ($global:state.planRole) {
                    @(@{ roleType = 'CustomRole'; permissions = @(@{ actions = @('Microsoft.Web/serverfarms/read', 'Microsoft.Web/serverfarms/join/action'); notActions = @(); dataActions = @(); notDataActions = @() }); assignableScopes = @('/subscriptions/subscription/resourceGroups/shared-shared-rg') })
                } else { @() }
            } else {
                $body = Get-Content -Raw -LiteralPath $args[([array]::IndexOf($args, '--role-definition') + 1)] | ConvertFrom-Json
                if (@($body.Actions).Count -ne 2 -or $body.Actions -notcontains 'Microsoft.Web/serverfarms/join/action') { throw 'Wrong plan role permissions' }
                $global:state.planRole = $true
                $global:changes += 'plan role'
                @{}
            }
        }
        default { throw "Unexpected az command: $args" }
    }
    if ($args -contains 'json') {
        if ($null -eq $json) { $json = @() }
        (ConvertTo-Json -InputObject $json -Depth 20) -split "`n"
    }
}

function gh {
    $global:calls++
    $global:LASTEXITCODE = 0
    $endpoint = @($args | Where-Object { $_ -like 'repos/*' })[0]
    if ($args -contains '--method') {
        $method = $args[([array]::IndexOf($args, '--method') + 1)]
        $body = if ($args -contains '--input') { Get-Content -Raw -LiteralPath $args[([array]::IndexOf($args, '--input') + 1)] | ConvertFrom-Json } else { $null }
        $global:changes += "$method $endpoint"
        if ($endpoint -eq 'repos/owner/repo/environments/production') { $global:state.environment = $true }
        elseif ($endpoint -like '*/deployment-branch-policies' -and $method -eq 'POST') { $global:state.policies += @{ id = 1; name = $body.name; type = $body.type } }
        elseif ($endpoint -like '*/deployment-branch-policies/*' -and $method -eq 'DELETE') {
            $id = [int] ($endpoint -split '/')[-1]
            $global:state.policies = @($global:state.policies | Where-Object { $_.id -ne $id })
        }
        elseif ($endpoint -like '*/variables' -and $method -eq 'POST') { $global:state.variables[$body.name] = $body.value }
        else { throw "Unexpected gh write: $method $endpoint" }
    } else {
        $json = switch -Wildcard ($endpoint) {
            'repos/owner/repo' { @{ full_name = 'owner/repo' } }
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
if ($preview -notmatch 'Dry run' -or $global:calls -ne 0) { throw 'Dry run called Azure or GitHub' }
$global:answer = 'no'
try {
    & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
    throw 'Cancellation was ignored'
} catch {
    if ($_ -notmatch 'Setup cancelled') { throw }
}
if ($global:changes.Count -ne 0) { throw 'Cancellation changed resources' }
$global:answer = 'yes'
& $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
if ($global:state.variables.Count -ne 10 -or $global:state.variables.DATABASE_NAME -ne 'testapp') { throw 'Missing deployment variables' }
if ($global:state.roles.Count -ne 2 -or $global:state.policies.Count -ne 1) { throw 'Wrong roles or policies' }
$global:changes = @()
& $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
if ($global:changes.Count -ne 0) { throw "Second run changed resources: $($global:changes -join ', ')" }
$global:state.policies += @{ id = 2; name = 'main'; type = 'branch' }
& $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
if ($global:state.policies.Count -ne 1 -or $global:state.policies[0].name -ne 'v*') { throw 'Unexpected production policy remains' }
$global:changes = @()
$global:badCredential = $true
try {
    & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
    throw 'Unsafe federation was accepted'
} catch {
    if ($_ -notmatch 'other federated credentials') { throw }
}
if ($global:changes.Count -ne 0) { throw 'Unsafe federation changed resources' }
$global:badCredential = $false
$global:storedCredential = $true
try {
    & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
    throw 'Stored service principal credential was accepted'
} catch {
    if ($_ -notmatch 'stored credentials') { throw }
}
$global:storedCredential = $false
$global:state.roles += @{ id = '/other/owner'; roleDefinitionName = 'Owner'; scope = '/other' }
try {
    & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
    throw 'Additional role assignment was accepted'
} catch {
    if ($_ -notmatch 'other role assignments') { throw }
}
if ($global:changes.Count -ne 0) { throw 'Unexpected principal privileges changed resources' }
$global:state.roles = @($global:state.roles | Where-Object { $_.id -ne '/other/owner' })
$global:failCommand = 'account show'
try {
    & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
    throw 'Azure failure was accepted'
} catch {
    if ($_ -notmatch 'Azure command failed') { throw }
}
if ($global:changes.Count -ne 0) { throw 'Azure failure changed resources' }
Write-Host 'Azure app setup dry run and repeat run passed'
