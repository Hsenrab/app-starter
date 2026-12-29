# area: checks
param([string] $Script)

$ErrorActionPreference = 'Stop'
$global:changes = @()
$global:calls = 0
$global:azCalls = 0
$oldSubject = 'repo:owner/repo:environment:production'
$newSubject = 'repo:owner@1/repo@2:environment:production'
$global:oidc = @{ use_default = $true; use_immutable_subject = $false; sub_claim_prefix = 'repo:owner/repo' }
$global:failOidc = $false
$global:expectedSubject = $oldSubject
$global:credentialName = 'github-production'
$global:credentialSubject = $oldSubject
$global:answer = 'yes'
$global:failCommand = ''
$global:badCredential = $false
$global:storedCredential = $false
$global:failPsql = 0
$global:psqlCalls = 0
$global:firewall = @()
$global:waited = $false
$global:failCleanup = $false
$global:queryCaptureMode = 'none'
$global:failQueryParameter = $false
$global:cleanupWarnings = @()
$global:state = @{
    environment = $false
    policies = @()
    variables = @{}
    group = $false
    identity = $false
    app = $false
    appNotes = ''
    credential = $false
    principal = $false
    planRole = $false
    roles = @()
}

function Read-Host { return $global:answer }

function az {
    $global:calls++
    $global:azCalls++
    $global:LASTEXITCODE = 0
    $command = "$($args[0]) $($args[1])"
    if ($command -eq $global:failCommand) { $global:LASTEXITCODE = 1; return }
    $json = switch ($command) {
        'account show' { @{ id = 'subscription'; tenantId = 'tenant' } }
        'account get-access-token' { @{ accessToken = 'test-token' } }
        'appservice plan' { @(@{ name = 'shared-plan'; id = '/plan'; location = 'Sweden Central' }) }
        'postgres flexible-server' {
            if ($args[2] -eq 'list') { @(@{ name = 'shared-pg-123'; fullyQualifiedDomainName = 'server.example' }) }
            elseif ($args[2] -eq 'parameter' -and $args[3] -eq 'show') {
                if ($args[([array]::IndexOf($args, '--resource-group') + 1)] -ne 'shared-shared-rg' -or
                    $args[([array]::IndexOf($args, '--server-name') + 1)] -ne 'shared-pg-123' -or
                    $args[([array]::IndexOf($args, '--name') + 1)] -ne 'pg_qs.query_capture_mode') { throw 'Wrong Query Store parameter' }
                if ($global:failQueryParameter) { $global:LASTEXITCODE = 1; return }
                @{ value = $global:queryCaptureMode }
            }
            elseif ($args[2] -eq 'firewall-rule') {
                if ($args[([array]::IndexOf($args, '--server-name') + 1)] -ne 'shared-pg-123' -or
                    $args -contains '--rule-name') { throw 'Wrong firewall arguments' }
                $rule = $args[([array]::IndexOf($args, '--name') + 1)]
                if ($args[3] -eq 'create') {
                    if ($args[([array]::IndexOf($args, '--start-ip-address') + 1)] -ne '192.0.2.1' -or
                        $args[([array]::IndexOf($args, '--end-ip-address') + 1)] -ne '192.0.2.1') { throw 'Wrong firewall IP' }
                    $global:firewall += $rule
                    $global:waited = $false
                } elseif ($args[3] -eq 'delete') {
                    if ($global:failCleanup) { $global:LASTEXITCODE = 1; return }
                    $global:firewall = @($global:firewall | Where-Object { $_ -ne $rule })
                }
                else { throw 'Unexpected firewall command' }
                @{}
            } else { throw 'Unexpected PostgreSQL command' }
        }
        'monitor app-insights' { @{ connectionString = 'InstrumentationKey=example' } }
        'ad app' {
            switch ($args[2]) {
                'list' { if ($global:state.app) { @(@{ displayName = 'testapp-github-deploy'; appId = 'client' }) } else { @() } }
                'show' { @{ appId = 'client'; notes = $global:state.appNotes; passwordCredentials = @(); keyCredentials = @() } }
                'federated-credential' {
                    if ($args[3] -eq 'list') {
                        if ($global:state.credential) {
                            $name = if ($global:badCredential) { 'added-by-hand' } else { $global:credentialName }
                            $subject = if ($global:badCredential) { 'repo:owner/repo:ref:refs/heads/main' } else { $global:credentialSubject }
                            @(@{ name = $name; issuer = 'https://token.actions.githubusercontent.com'; subject = $subject; audiences = @('api://AzureADTokenExchange') })
                        } else { @() }
                    } else {
                        $body = Get-Content -Raw -LiteralPath $args[([array]::IndexOf($args, '--parameters') + 1)] | ConvertFrom-Json
                        if ($body.subject -cne $global:expectedSubject -or $body.name -cne 'github-production') { throw 'Wrong federation subject' }
                        if ($args[3] -eq 'update' -and $args[([array]::IndexOf($args, '--federated-credential-id') + 1)] -cne 'github-production') { throw 'Wrong credential updated' }
                        if (-not $global:state.environment -or @($global:state.policies | Where-Object { $_.type -ne 'tag' }).Count -gt 0) { throw 'Federation preceded environment restrictions' }
                        $global:state.credential = $true
                        $global:credentialSubject = $body.subject
                        $global:changes += "credential $($args[3])"
                        @{}
                    }
                }
            }
        }
        'group list' { if ($global:state.group) { @(@{ name = 'testapp-rg'; id = '/group'; location = 'swedencentral'; tags = @{ app = 'testapp' } }) } else { @() } }
        'group create' { $global:state.group = $true; $global:changes += 'group'; @{} }
        'identity list' { if ($global:state.identity) { @(@{ name = 'testapp-id' }) } else { @() } }
        'identity create' { $global:state.identity = $true; $global:changes += 'identity'; @{} }
        'identity show' { @{ principalId = '11111111-1111-1111-1111-111111111111' } }
        'ad signed-in-user' { @{ userPrincipalName = 'admin@example.com' } }
        'ad sp' {
            if ($args[2] -eq 'list') { if ($global:state.principal) { @(@{ id = 'principal' }) } else { @() } }
            elseif ($args[2] -eq 'show') {
                $passwords = if ($global:storedCredential) { @(@{ keyId = 'unexpected' }) } else { @() }
                @{ id = 'principal'; passwordCredentials = $passwords; keyCredentials = @() }
            }
            else { $global:state.principal = $true; $global:changes += 'principal'; @{ id = 'principal' } }
        }
        'rest --method' {
            if ($args[2] -ne 'post' -or $args[([array]::IndexOf($args, '--url') + 1)] -ne 'https://graph.microsoft.com/v1.0/applications') { throw 'Unexpected Graph request' }
            $path = $args[([array]::IndexOf($args, '--body') + 1)].Substring(1)
            $body = Get-Content -Raw -LiteralPath $path | ConvertFrom-Json
            if ($body.displayName -cne 'testapp-github-deploy' -or $body.signInAudience -cne 'AzureADMyOrg' -or $body.notes -cne 'app-starter setup-azure: owner/repo') { throw 'Wrong app registration' }
            $global:state.app = $true
            $global:state.appNotes = $body.notes
            $global:changes += 'app'
            @{ appId = 'client' }
        }
        'role assignment' {
            $scope = if ($args -contains '--scope') { $args[([array]::IndexOf($args, '--scope') + 1)] } else { '' }
            if ($args[2] -eq 'list') {
                @($global:state.roles | Where-Object { $_.scope -eq $scope })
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
                    @(@{ roleName = 'shared-plan-join' })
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

function Invoke-RestMethod { return '192.0.2.1' }
function Start-Sleep {
    param([int] $Seconds)
    if ($Seconds -ne 120 -or $global:firewall.Count -ne 1) { throw 'Wrong firewall propagation wait' }
    $global:waited = $true
}
function Write-Warning {
    param([string] $Message, $WarningAction)
    $global:cleanupWarnings += $Message
}

function psql {
    $sql = $input | Out-String
    $global:psqlCalls++
    if ($args -notcontains 'ON_ERROR_STOP=1' -or $args -notcontains '--no-psqlrc' -or
        $env:PGPASSWORD -ne 'test-token' -or $env:PGSSLMODE -ne 'verify-full' -or
        $global:firewall.Count -ne 1 -or -not $global:waited) { throw 'Unsafe psql invocation' }
    if ($args[-1] -eq 'azure_sys') {
        if ($sql -notmatch 'query_store.query_texts_view' -or $sql -notmatch 'query_store.qs_view') { throw 'Missing retained Query Store data check' }
    } elseif ($args[-1] -eq 'postgres') {
        if ($sql -notmatch 'pgaadauth_create_principal_with_oid' -or $sql -notmatch 'REVOKE ALL ON DATABASE "testapp" FROM PUBLIC' -or
            $sql -notmatch 'has_database_privilege' -or $sql -notmatch 'CREATE DATABASE') { throw 'Missing database isolation or provisioning' }
        if ($sql -notmatch "datname NOT IN \('testapp', 'azure_sys', 'azure_maintenance'\)" -or
            $sql -notmatch "(?s)REVOKE ALL ON DATABASE .*right\(r.rolname, 3\) = '-id'.*r.rolname <> 'testapp-id'.*has_database_privilege\(r.oid, 'testapp', 'CONNECT'\).*GRANT CONNECT") {
            throw 'Missing managed database exclusions or existing app role isolation'
        }
        if ([regex]::Matches($sql, "datname NOT IN \('testapp', 'azure_sys', 'azure_maintenance'\)").Count -ne 2) {
            throw 'Both database audits must exclude managed databases'
        }
    } elseif ($args[-1] -eq 'testapp') {
        if ($sql -notmatch 'GRANT USAGE, CREATE ON SCHEMA public TO "testapp-id"') { throw 'Missing schema grant' }
    } else { throw 'Wrong database' }
    if ($env:SETUP_SQL_DIR) {
        Set-Content -LiteralPath (Join-Path $env:SETUP_SQL_DIR "$($args[-1]).sql") -Value $sql -Encoding utf8
    }
    $global:LASTEXITCODE = if ($global:psqlCalls -eq $global:failPsql) { 1 } else { 0 }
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
            'repos/owner/repo' { @{ id = 2; name = 'repo'; full_name = 'owner/repo'; owner = @{ login = 'owner'; id = 1 } } }
            'repos/owner/repo/actions/oidc/customization/sub' {
                if ($global:failOidc) { $global:LASTEXITCODE = 1 }
                $global:oidc
            }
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

function Test-Preview {
    param([hashtable] $Oidc, [string] $Subject)
    $global:oidc = $Oidc
    $preview = & $Script -App testapp -Repo owner/repo -SharedPrefix shared 6>&1 | Out-String
    if ($preview -notmatch 'Dry run' -or -not $preview.Contains("trust only $Subject and")) { throw "Dry run did not print $Subject" }
}
$oldFormat = $global:oidc
$newFormat = @{ use_default = $true; use_immutable_subject = $true; sub_claim_prefix = 'repo:owner@1/repo@2' }
$newDefaultFormat = @{ use_default = $true; use_immutable_subject = $false; sub_claim_prefix = 'repo:owner@1/repo@2' }
Test-Preview $oldFormat $oldSubject
Test-Preview $newFormat $newSubject
Test-Preview $newDefaultFormat $newSubject
Test-Preview @{ use_default = $false; include_claim_keys = @('repo', 'context'); sub_claim_prefix = 'repo:owner@1/repo@2' } $newSubject
Test-Preview @{ use_default = $false; include_claim_keys = @('context', 'repo'); sub_claim_prefix = 'repo:owner/repo' } 'environment:production:repo:owner/repo'
foreach ($unclear in @(
    @{ use_default = $true },
    @{ use_default = $true; sub_claim_prefix = 'repo:owner@9/repo@2' },
    @{ use_default = $true; use_immutable_subject = $true; sub_claim_prefix = 'repo:owner/repo' },
    @{ sub_claim_prefix = 'repo:owner/repo' },
    @{ use_default = $false; sub_claim_prefix = 'repo:owner/repo' },
    @{ use_default = $false; include_claim_keys = @('repo'); sub_claim_prefix = 'repo:owner/repo' },
    @{ use_default = $false; include_claim_keys = @('repo', 'context', 'ref'); sub_claim_prefix = 'repo:owner/repo' },
    'read failure'
)) {
    $global:failOidc = $unclear -eq 'read failure'
    $global:oidc = if ($global:failOidc) { $oldFormat } else { $unclear }
    try {
        & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
        throw 'Unclear subject format was accepted'
    } catch {
        if ($_ -notmatch 'Cannot (tell|build).*sign-in subject.*gh api') { throw }
    }
}
$global:failOidc = $false
$global:oidc = $oldFormat
if ($global:azCalls -ne 0 -or $global:changes.Count -ne 0) { throw 'Dry run or unclear subject called Azure or changed resources' }
$global:calls = 0
try {
    & $Script -App shared-shared -Repo owner/repo -SharedPrefix shared -Apply
    throw 'Shared group collision was accepted'
} catch {
    if ($_ -notmatch 'must differ') { throw }
}
if ($global:calls -ne 0) { throw 'Shared group collision called Azure or GitHub' }
$global:answer = 'no'
try {
    & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
    throw 'Cancellation was ignored'
} catch {
    if ($_ -notmatch 'Setup cancelled') { throw }
}
if ($global:changes.Count -ne 0) { throw 'Cancellation changed resources' }
$global:answer = 'yes'
foreach ($mode in @('all', '', 'unreadable')) {
    $global:queryCaptureMode = $mode
    $global:failQueryParameter = $mode -eq 'unreadable'
    try {
        & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
        throw 'Unsafe Query Store configuration was accepted'
    } catch {
        if ($_ -notlike '*Query Store is on for the shared server; turn it off (pg_qs.query_capture_mode = none) before app set-up.*') { throw }
    }
    if ($global:changes.Count -ne 0 -or $global:psqlCalls -ne 0) { throw 'Unsafe Query Store configuration changed resources' }
}
$global:queryCaptureMode = 'none'
$global:failQueryParameter = $false
$global:state.app = $true
foreach ($notes in @('', 'app-starter setup-azure: other/repo')) {
    $global:state.appNotes = $notes
    try {
        & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
        throw 'Unowned app registration was accepted'
    } catch {
        if ($_ -notmatch 'delete it or choose another name') { throw }
    }
    if ($global:changes.Count -ne 0) { throw 'Unowned app registration changed resources' }
}
$global:state.app = $false
& $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
if ($global:state.variables.Count -ne 10 -or $global:state.variables.DATABASE_NAME -ne 'testapp') { throw 'Missing deployment variables' }
if ($global:state.roles.Count -ne 2 -or $global:state.policies.Count -ne 1) { throw 'Wrong roles or policies' }
if ($global:psqlCalls -ne 3 -or $global:firewall.Count -ne 0 -or $env:PGPASSWORD) { throw 'Database setup or cleanup failed' }
if (@($global:state.roles | Where-Object {
    ($_.roleDefinitionName -eq 'Contributor' -and $_.scope -eq '/subscriptions/subscription/resourceGroups/testapp-rg') -or
    ($_.roleDefinitionName -eq 'shared-plan-join' -and $_.scope -eq '/plan')
}).Count -ne 2) { throw 'Wrong role scopes' }
$global:changes = @()
$repeatOutput = & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply 6>&1 | Out-String
if (-not $repeatOutput.Contains("credential trusts $oldSubject.")) { throw 'Repeat run did not print the trusted subject' }
if ($global:changes.Count -ne 0) { throw "Second run changed resources: $($global:changes -join ', ')" }
if ($global:psqlCalls -ne 6 -or $global:firewall.Count -ne 0 -or $env:PGPASSWORD) { throw 'Repeat database setup or cleanup failed' }
foreach ($offset in @(1, 2, 3)) {
    $global:failPsql = $global:psqlCalls + $offset
    try {
        & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
        throw 'PostgreSQL failure was accepted'
    } catch {
        if ($_ -notmatch 'PostgreSQL .* failed|Query Store retained data check failed') { throw }
    }
    if ($offset -eq 1 -and $global:psqlCalls -ne $global:failPsql) { throw 'Setup continued after the Query Store data check failed' }
    if ($global:firewall.Count -ne 0 -or $env:PGPASSWORD) { throw 'PostgreSQL failure left firewall or token behind' }
}
$global:failPsql = 0
foreach ($failSetup in @($true, $false)) {
    $global:failCleanup = $true
    $global:cleanupWarnings = @()
    if ($failSetup) { $global:failPsql = $global:psqlCalls + 2 }
    try {
        & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
        throw 'Firewall cleanup failure was accepted'
    } catch {
        $expected = if ($failSetup) { 'PostgreSQL database and login setup failed' } else { 'Azure command failed' }
        if ($_ -notmatch $expected) { throw }
    }
    if ($global:firewall.Count -ne 1 -or $env:PGPASSWORD -or $global:cleanupWarnings.Count -ne 1 -or
        $global:cleanupWarnings[0] -notlike "*$($global:firewall[0])*shared-pg-123*may remain open*") {
        throw 'Firewall cleanup failure was not reported'
    }
    $global:firewall = @()
    $global:failPsql = 0
    $global:failCleanup = $false
}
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
$global:oidc = $newDefaultFormat
$global:expectedSubject = $newSubject
$global:credentialName = 'added-by-hand'
foreach ($credentialSubject in @($oldSubject, $newSubject)) {
    $global:credentialSubject = $credentialSubject
    try {
        & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
        throw 'Credential not created by setup was accepted'
    } catch {
        if ($_ -notmatch 'other federated credentials') { throw }
    }
    if ($global:changes.Count -ne 0) { throw 'Credential not created by setup changed resources' }
}
$global:credentialSubject = $oldSubject
$global:credentialName = 'github-production'
& $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
if (($global:changes -join ',') -cne 'credential update' -or $global:credentialSubject -cne $newSubject) { throw 'Out-of-date subject was not replaced' }
$global:changes = @()
$global:storedCredential = $true
try {
    & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
    throw 'Stored service principal credential was accepted'
} catch {
    if ($_ -notmatch 'stored credentials') { throw }
}
$global:storedCredential = $false
$global:failCommand = 'account show'
try {
    & $Script -App testapp -Repo owner/repo -SharedPrefix shared -Apply
    throw 'Azure failure was accepted'
} catch {
    if ($_ -notmatch 'Azure command failed') { throw }
}
if ($global:changes.Count -ne 0) { throw 'Azure failure changed resources' }
Write-Host 'Azure app setup dry run and repeat run passed'
