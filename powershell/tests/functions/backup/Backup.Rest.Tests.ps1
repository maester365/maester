# Backup of the Azure Resource Manager, Microsoft Fabric and Power Platform types: rest catalogue entries
# (Read-MtBackupRestType), the transport (Invoke-MtBackupRestRequest), the Azure scopes (Get-MtBackupAzureScope) and
# how Backup-MtTenant selects and records them. The services are mocks of Invoke-MtBackupRestRequest, Invoke-AzRest and
# Invoke-WebRequest. Fake ids and domains only.
BeforeAll {
    $script:OutputModeBefore = $env:MAESTER_OUTPUT_MODE
    $env:MAESTER_OUTPUT_MODE = 'Stream'
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:CataloguePath = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue-rest").Path
    $script:TenantId = 'fa4efa4e-0000-4000-8000-000000000000'

    function script:Get-TestEntry {
        param([string] $Type)
        Get-MtBackupCatalogue -CataloguePath $script:CataloguePath | Where-Object type -EQ $Type
    }

    function script:Read-TestType {
        param([string] $Type, [hashtable] $ScopeCache = @{})
        $entry = Get-TestEntry $Type
        & (Get-Module Maester) { param($e, $t, $c) Read-MtBackupRestType -Entry $e -TenantId $t -ScopeCache $c } $entry $script:TenantId $ScopeCache
    }

    # An error as Invoke-MtBackupRestRequest throws it.
    function script:New-TestRestError {
        param([string] $Path, [int] $Status, [string] $Code = 'x')
        "GET $Path failed with status $Status ($Code): denied"
    }

    # The error record Get-MtBackupAzureScope keeps for a list it could not read.
    function script:New-TestErrorRecord {
        param([string] $Message)
        try { throw $Message } catch { $_ }
    }
}

AfterAll {
    $env:MAESTER_OUTPUT_MODE = $script:OutputModeBefore
}

Describe 'Read-MtBackupRestType' {
    BeforeEach {
        $script:Calls = [System.Collections.Generic.List[object]]::new()
        $script:Answers = @{}
        $script:ConnectionTenant = $script:TenantId
        Mock -ModuleName Maester Get-MtBackupRestConnection { [pscustomobject]@{ Endpoint = $Endpoint; Connected = $true; TenantId = $script:ConnectionTenant } }
        Mock -ModuleName Maester Invoke-MtBackupRestRequest {
            $script:Calls.Add([pscustomobject]@{ Endpoint = $Endpoint; Path = $Path; Method = $Method })
            foreach ($pattern in $script:Answers.Keys) {
                if ($Path -like $pattern) {
                    $answer = $script:Answers[$pattern]
                    if ($answer -is [scriptblock]) { return & $answer }
                    return $answer
                }
            }
            throw "No mock answer for $Path"
        }
    }

    It 'reads the rows of value when the entry names no list property, keyed by a property of each row' {
        $script:Answers['/v1/admin/tenantsettings'] = '{"value":[{"settingName":"AllowGuests","title":"Guests can access Fabric","enabled":true,"tenantSettingGroup":"Export"},{"settingName":"PublishToWeb","title":"Publish to web","enabled":false}]}'

        $result = Read-TestType 'fabric/tenant-settings'

        $result.Status | Should -Be 'complete'
        @($result.Objects.Key) | Should -Be @('AllowGuests', 'PublishToWeb')
        $result.Objects[0].Name | Should -Be 'Guests can access Fabric'
        $result.Objects[1].Value.ToJsonString() | Should -BeExactly '{"settingName":"PublishToWeb","title":"Publish to web","enabled":false}'
        $script:Calls[0].Endpoint | Should -Be 'fabric'
    }

    It 'follows continuationUri and nextLink to the last page' {
        $script:Answers['/v1/admin/tenantsettings'] = '{"value":[{"settingName":"A","title":"A"}],"continuationUri":"https://api.fabric.example/v1/admin/tenantsettings?continuationToken=2"}'
        $script:Answers['https://api.fabric.example/*'] = '{"value":[{"settingName":"B","title":"B"}]}'

        $result = Read-TestType 'fabric/tenant-settings'

        @($result.Objects.Key) | Should -Be @('A', 'B')
        $script:Calls | Should -HaveCount 2
    }

    It 'sends a POST list once, stores a singleton under the empty key and names it after the type' {
        $script:Answers['/providers/Microsoft.BusinessAppPlatform/listTenantSettings*'] = '{"@odata.context":"x","disableTrialEnvironmentCreationByNonAdminUsers":true,"powerPlatform":{"search":{"disableDocsSearch":false}}}'

        $result = Read-TestType 'power-platform/tenant-settings'

        $result.Status | Should -Be 'complete'
        $result.Objects | Should -HaveCount 1
        $result.Objects[0].Key | Should -BeExactly ''
        $result.Objects[0].Name | Should -Be (Get-TestEntry 'power-platform/tenant-settings').displayName
        $result.Objects[0].Value.ToJsonString() | Should -Not -Match 'odata.context'
        $script:Calls[0].Method | Should -Be 'POST'
        $script:Calls[0].Path | Should -BeExactly '/providers/Microsoft.BusinessAppPlatform/listTenantSettings?api-version=2023-06-01'
    }

    It 'names an object by a dotted path and reads its children, with {tenantId} and {id} filled in' {
        $script:Answers['/providers/Microsoft.BusinessAppPlatform/scopes/admin/apiPolicies*'] = '{"value":[{"name":"fa4efa4e-0000-4000-8000-00000000d001","properties":{"displayName":"Block social connectors"}}]}'
        $script:Answers['*/policies/fa4efa4e-0000-4000-8000-00000000d001/policyconnectorconfigurations'] = '{"value":[{"connectorId":"shared_twitter","endpointRules":[]}]}'
        $script:Answers['*/policies/fa4efa4e-0000-4000-8000-00000000d001/urlPatterns'] = { throw (New-TestRestError '/urlPatterns' 404 'NotFound') }

        $result = Read-TestType 'power-platform/dlp-policy'

        $result.Status | Should -Be 'complete'
        $result.Objects[0].Name | Should -Be 'Block social connectors'
        $result.Objects[0].Value['connectorConfigurations'].ToJsonString() | Should -BeExactly '[{"connectorId":"shared_twitter","endpointRules":[]}]'
        $result.Objects[0].Value.ContainsKey('urlPatterns') | Should -BeFalse -Because 'a 404 the child ignores means nothing is set there'
        $script:Calls.Path | Should -Contain "/providers/PowerPlatform.Governance/v1/tenants/$($script:TenantId)/policies/fa4efa4e-0000-4000-8000-00000000d001/policyconnectorconfigurations"
        $result.Gaps | Should -HaveCount 0
    }

    It 'keeps the object and makes the type partial when a child read fails' {
        $script:Answers['/providers/Microsoft.BusinessAppPlatform/scopes/admin/apiPolicies*'] = '{"value":[{"name":"p1","properties":{"displayName":"P1"}}]}'
        $script:Answers['*/policyconnectorconfigurations'] = { throw (New-TestRestError '/c' 500 'InternalError') }
        $script:Answers['*/urlPatterns'] = '{"value":[]}'

        $result = Read-TestType 'power-platform/dlp-policy'

        $result.Status | Should -Be 'partial'
        $result.Objects | Should -HaveCount 1
        $result.Gaps | Should -HaveCount 1
        $result.Gaps[0].key | Should -Be 'p1'
        $result.Gaps[0].detail | Should -BeLike 'connectorConfigurations: *'
    }

    It 'stores a forbidden read as one gap and the type as forbidden' {
        $script:Answers['/v1/admin/tenantsettings'] = { throw (New-TestRestError '/v1/admin/tenantsettings' 403 'InsufficientScopes') }

        $result = Read-TestType 'fabric/tenant-settings'

        $result.Status | Should -Be 'forbidden'
        $result.Objects | Should -HaveCount 0
        $result.Gaps | Should -HaveCount 1
        $result.Gaps[0].key | Should -BeNullOrEmpty
    }

    It 'reads a scoped entry at every management group and subscription, once per object' {
        $cache = @{
            managementGroup = @([pscustomobject]@{ Kind = 'managementGroup'; Path = 'providers/Microsoft.Management/managementGroups/root'; Name = 'Root' })
            subscription    = @([pscustomobject]@{ Kind = 'subscription'; Path = 'subscriptions/fa4efa4e-0000-4000-8000-0000000000a1'; Name = 'Prod' })
        }
        $assignment = '{"id":"/providers/Microsoft.Management/managementGroups/root/providers/Microsoft.Authorization/roleAssignments/r1","name":"r1","properties":{"principalId":"fa4efa4e-0000-4000-8000-0000000000b1"}}'
        $script:Answers['/providers/Microsoft.Management/managementGroups/root/*'] = "{`"value`":[$assignment]}"
        # A subscription lists the assignment it inherits too.
        $script:Answers['/subscriptions/*'] = "{`"value`":[$assignment,{`"id`":`"/subscriptions/fa4efa4e-0000-4000-8000-0000000000a1/providers/Microsoft.Authorization/roleAssignments/r2`",`"name`":`"r2`"}]}"

        $result = Read-TestType 'azure/role-assignment' -ScopeCache $cache

        $result.Status | Should -Be 'complete'
        $result.Objects | Should -HaveCount 2
        $script:Calls | Should -HaveCount 2
        $script:Calls[0].Path | Should -BeExactly '/providers/Microsoft.Management/managementGroups/root/providers/Microsoft.Authorization/roleAssignments?$filter=atScope%28%29&api-version=2022-04-01'
    }

    It 'makes a failed scope a gap for that scope and the type partial' {
        $cache = @{
            managementGroup = @()
            subscription    = @(
                [pscustomobject]@{ Kind = 'subscription'; Path = 'subscriptions/s1'; Name = 'One' }
                [pscustomobject]@{ Kind = 'subscription'; Path = 'subscriptions/s2'; Name = 'Two' }
            )
        }
        $script:Answers['/subscriptions/s1/*'] = '{"value":[{"id":"/subscriptions/s1/x/r1","name":"r1"}]}'
        $script:Answers['/subscriptions/s2/*'] = { throw (New-TestRestError '/subscriptions/s2' 403 'AuthorizationFailed') }

        $result = Read-TestType 'azure/role-assignment' -ScopeCache $cache

        $result.Status | Should -Be 'partial'
        $result.Objects | Should -HaveCount 1
        $result.Gaps[0].key | Should -Be 'subscriptions/s2'
        $result.Gaps[0].reason | Should -Be 'forbidden'
    }

    It 'still reads the subscriptions when the management groups cannot be listed' {
        $cache = @{
            managementGroup      = @()
            managementGroupError = (New-TestErrorRecord 'GET /providers/Microsoft.Management/managementGroups failed with status 403 (AuthorizationFailed): denied')
            subscription         = @([pscustomobject]@{ Kind = 'subscription'; Path = 'subscriptions/s1'; Name = 'One' })
        }
        $script:Answers['/subscriptions/s1/*'] = '{"value":[]}'

        $result = Read-TestType 'azure/role-assignment' -ScopeCache $cache

        $result.Status | Should -Be 'complete'
        $result.Gaps | Should -HaveCount 0
    }

    It 'reads nothing at a type whose only scope cannot be listed, and stores why' {
        $entry = Get-TestEntry 'azure/role-assignment'
        $entry.source.scope = @('managementGroup')
        $cache = @{ managementGroup = @(); managementGroupError = (New-TestErrorRecord 'GET /providers/Microsoft.Management/managementGroups failed with status 403 (AuthorizationFailed): denied') }

        $result = & (Get-Module Maester) { param($e, $t, $c) Read-MtBackupRestType -Entry $e -TenantId $t -ScopeCache $c } $entry $script:TenantId $cache

        $result.Status | Should -Be 'forbidden'
        $result.Gaps[0].detail | Should -BeLike 'The Azure managementGroups could not be listed: *'
        $script:Calls | Should -HaveCount 0
    }

    It 'reads nothing with a connection for another tenant, and stores why' {
        $script:ConnectionTenant = 'fa4efa4e-0000-4000-8000-0000000000ff'

        $result = Read-TestType 'fabric/tenant-settings'

        $result.Status | Should -Be 'failed'
        $result.Gaps[0].detail | Should -BeLike '*is for tenant fa4efa4e-0000-4000-8000-0000000000ff*'
        $script:Calls | Should -HaveCount 0
    }

    It 'makes an answer without its list a gap rather than an empty type' {
        $script:Answers['/v1/admin/tenantsettings'] = '{"tenantSettings":[{"settingName":"A","title":"A"}]}'

        $result = Read-TestType 'fabric/tenant-settings'

        $result.Status | Should -Be 'failed'
        $result.Gaps[0].detail | Should -BeLike "*no 'value' list*"
    }

    It 'reads the management groups but makes the type partial when the subscriptions cannot be listed' {
        $cache = @{
            managementGroup   = @([pscustomobject]@{ Kind = 'managementGroup'; Path = 'providers/Microsoft.Management/managementGroups/root'; Name = 'Root' })
            subscription      = @()
            subscriptionError = (New-TestErrorRecord 'GET /subscriptions failed with status 403 (AuthorizationFailed): denied')
        }
        $script:Answers['/providers/Microsoft.Management/managementGroups/root/*'] = '{"value":[{"id":"/x/r1","name":"r1"}]}'

        $result = Read-TestType 'azure/role-assignment' -ScopeCache $cache

        $result.Status | Should -Be 'partial'
        $result.Objects | Should -HaveCount 1
        $result.Gaps[0].detail | Should -BeLike 'The Azure subscriptions could not be listed: *'
    }

    It 'stores one gap per list and reads nothing when no scope could be listed' {
        $cache = @{
            managementGroup      = @()
            managementGroupError = (New-TestErrorRecord 'GET /providers/Microsoft.Management/managementGroups failed with status 403 (AuthorizationFailed): denied')
            subscription         = @()
            subscriptionError    = (New-TestErrorRecord 'GET /subscriptions failed with status 403 (AuthorizationFailed): denied')
        }

        $result = Read-TestType 'azure/role-assignment' -ScopeCache $cache

        $result.Status | Should -Be 'forbidden'
        $result.Gaps | Should -HaveCount 2
        $script:Calls | Should -HaveCount 0
    }

    It 'reads a single child at the object key path' {
        $script:Answers['/providers/Microsoft.Management/managementGroups`?*'] = '{"value":[{"id":"/providers/Microsoft.Management/managementGroups/root","name":"root","properties":{"displayName":"Tenant Root Group"}}]}'
        $script:Answers['/providers/Microsoft.Management/managementGroups/root`?*'] = '{"id":"/providers/Microsoft.Management/managementGroups/root","properties":{"children":[{"name":"platform"}]}}'

        $result = Read-TestType 'azure/management-group'

        $result.Objects[0].Name | Should -Be 'Tenant Root Group'
        $result.Objects[0].Value['details']['properties']['children'][0]['name'].GetValue[string]() | Should -Be 'platform'
    }
}

Describe 'Get-MtBackupAzureScope' {
    BeforeEach {
        Mock -ModuleName Maester Invoke-MtBackupRestRequest {
            if ($Path -like '/subscriptions*') {
                return '{"value":[{"subscriptionId":"s1","displayName":"One","state":"Enabled"},{"subscriptionId":"s2","displayName":"Old","state":"Disabled"}]}'
            }
            throw 'GET /providers/Microsoft.Management/managementGroups failed with status 403 (AuthorizationFailed): denied'
        }
    }

    It 'lists the enabled subscriptions once a run and keeps why the management groups could not be listed' {
        $cache = @{}
        $first = @(& (Get-Module Maester) { param($c) Get-MtBackupAzureScope -Kind managementGroup, subscription -Cache $c } $cache)
        $second = @(& (Get-Module Maester) { param($c) Get-MtBackupAzureScope -Kind subscription -Cache $c } $cache)

        @($first.Path) | Should -Be @('subscriptions/s1')
        @($second.Path) | Should -Be @('subscriptions/s1')
        $cache['managementGroupError'] | Should -Not -BeNullOrEmpty
        Should -Invoke -ModuleName Maester Invoke-MtBackupRestRequest -Times 2 -Exactly
    }
}

Describe 'Invoke-MtBackupRestRequest' {
    BeforeEach {
        $script:Token = [securestring]::new(); 'fake-token'.ToCharArray() | ForEach-Object { $script:Token.AppendChar($_) }
        Mock -ModuleName Maester Get-MtBackupRestConnection {
            [pscustomobject]@{ Endpoint = $Endpoint; Name = 'Microsoft Fabric'; Connected = $true; Reason = $null; BaseUri = 'https://api.fabric.example'; Token = $script:Token }
        }
        Mock -ModuleName Maester Start-Sleep { }
    }

    It 'sends the request with the bearer token and returns the content' {
        Mock -ModuleName Maester Invoke-WebRequest { [pscustomobject]@{ StatusCode = 200; Content = '{"value":[]}'; Headers = @{} } }

        & (Get-Module Maester) { Invoke-MtBackupRestRequest -Endpoint fabric -Path '/v1/admin/domains' } | Should -BeExactly '{"value":[]}'

        Should -Invoke -ModuleName Maester Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            "$Uri" -eq 'https://api.fabric.example/v1/admin/domains' -and $Authentication -eq 'Bearer' -and $Method -eq 'GET'
        }
    }

    It 'throws the status and the service error code for a failed request' {
        Mock -ModuleName Maester Invoke-WebRequest { [pscustomobject]@{ StatusCode = 403; Content = '{"errorCode":"InsufficientScopes","message":"No access"}'; Headers = @{} } }

        { & (Get-Module Maester) { Invoke-MtBackupRestRequest -Endpoint fabric -Path '/v1/admin/tenantsettings' } } |
            Should -Throw 'GET /v1/admin/tenantsettings failed with status 403 (InsufficientScopes): No access'
    }

    It 'waits and retries an answer of 429' {
        $script:Attempt = 0
        Mock -ModuleName Maester Invoke-WebRequest {
            $script:Attempt++
            if ($script:Attempt -eq 1) { return [pscustomobject]@{ StatusCode = 429; Content = ''; Headers = @{ 'Retry-After' = @('2') } } }
            [pscustomobject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
        }

        & (Get-Module Maester) { Invoke-MtBackupRestRequest -Endpoint fabric -Path '/v1/admin/tags' } | Should -BeExactly '{}'
        Should -Invoke -ModuleName Maester Start-Sleep -Times 1 -Exactly -ParameterFilter { $Milliseconds -eq 2000 }
    }

    It 'refuses a next page on another host' {
        Mock -ModuleName Maester Invoke-WebRequest { throw 'not sent' }
        { & (Get-Module Maester) { Invoke-MtBackupRestRequest -Endpoint fabric -Path 'https://elsewhere.example/v1/admin/tags' } } |
            Should -Throw '*next page is on elsewhere.example*'
        Should -Invoke -ModuleName Maester Invoke-WebRequest -Times 0
    }

    It 'says why it sent nothing when the endpoint is not connected' {
        Mock -ModuleName Maester Get-MtBackupRestConnection { [pscustomobject]@{ Endpoint = $Endpoint; Connected = $false; Reason = 'No Power Platform connection.' } }
        { & (Get-Module Maester) { Invoke-MtBackupRestRequest -Endpoint powerPlatform -Path '/x' } } | Should -Throw '*No Power Platform connection.*'
    }
}

Describe 'Backup-MtTenant with Azure, Fabric and Power Platform types' {
    BeforeEach {
        $script:Written = [System.Collections.Generic.List[object]]::new()
        $script:Manifest = $null
        $script:RestConnected = @('fabric')
        Mock -ModuleName Maester Test-MtConnection { $true }
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000' } }
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Test-MtBackupSnapshot { $false }
        Mock -ModuleName Maester Get-MtBackupSnapshot { @() }
        Mock -ModuleName Maester Enter-MtBackupStoreLock {
            $lock = [pscustomobject]@{}
            $lock | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }
            $lock
        }
        Mock -ModuleName Maester Write-MtBackupObject {
            $script:Written.Add([pscustomobject]@{ Type = $Type; Key = $Key; Json = $ObjectJson; ApiVersion = $ApiVersion; Source = $Source })
            [pscustomobject]@{ Key = $Key; Name = $Name; Sha256 = "sha-$Key"; ContentHash = "hash-$Key" }
        }
        Mock -ModuleName Maester Write-MtBackupManifest { $script:Manifest = $ManifestJson | ConvertFrom-Json; '/store/snapshots/x.json' }
        Mock -ModuleName Maester Protect-MtBackupJson { $Json }
        Mock -ModuleName Maester Invoke-MtGraphRequest { '{"id":"fa4efa4e-0000-4000-8000-00000000b001","displayName":"Offices"}' }
        Mock -ModuleName Maester Get-MtServiceConnection { $null }
        Mock -ModuleName Maester Start-MtBackupServiceRead { $null }
        Mock -ModuleName Maester Get-MtBackupRestConnection {
            $connected = $script:RestConnected -contains $Endpoint
            [pscustomobject]@{ Endpoint = $Endpoint; Name = $Endpoint; Connected = $connected; Reason = $(if (-not $connected) { "No $Endpoint connection." }); BaseUri = 'https://x.example'; Token = $null }
        }
        Mock -ModuleName Maester Invoke-MtBackupRestRequest {
            if ($Path -like '/v1/admin/tenantsettings*') { return '{"value":[{"settingName":"AllowGuests","title":"Guests"}]}' }
            throw "No mock answer for $Path"
        }
    }

    It 'reads the rest types of a connected endpoint and records the path each was read at' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath

        $summary.Status | Should -Be 'complete'
        $setting = $script:Written | Where-Object Type -EQ 'fabric/tenant-settings'
        $setting.Key | Should -Be 'AllowGuests'
        $setting.ApiVersion | Should -Be 'rest'
        $setting.Source | Should -Be '/v1/admin/tenantsettings'
        ($script:Manifest.types | Where-Object type -EQ 'fabric/tenant-settings').status | Should -Be 'complete'
    }

    It 'skips the types of an endpoint with no connection and lists them as skipped' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath
        foreach ($type in 'power-platform/dlp-policy', 'azure/role-assignment') {
            ($script:Manifest.types | Where-Object type -EQ $type).status | Should -Be 'skipped'
        }
        Should -Invoke -ModuleName Maester Invoke-MtBackupRestRequest -Times 0 -ParameterFilter { $Endpoint -ne 'fabric' }
    }

    It 'warns once per endpoint when the run named the service and it is not connected' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Service azure, fabric -WarningVariable warnings -WarningAction SilentlyContinue
        @($warnings | Where-Object { "$_" -like '*Connect-Maester -Service Azure*' }) | Should -HaveCount 1
    }

    It 'lists the rest reads with -WhatIf and reads nothing' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Service fabric -WhatIf -InformationVariable info 6>$null
        Should -Invoke -ModuleName Maester Invoke-MtBackupRestRequest -Times 0
        Should -Invoke -ModuleName Maester Write-MtBackupManifest -Times 0
    }
}
