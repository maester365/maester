[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'BeforeDiscovery data is consumed by -ForEach on the Describe block.')]
param()

BeforeDiscovery {
    $settingChecks = @(
        @{ Check = 'Test-MtCisaPowerPlatformEnvironmentCreation'; Setting = 'disableEnvironmentCreationByNonAdminUsers'; Nested = $false }
        @{ Check = 'Test-MtCisaPowerPlatformTrialEnvironmentCreation'; Setting = 'disableTrialEnvironmentCreationByNonAdminUsers'; Nested = $false }
        @{ Check = 'Test-MtCisaPowerPlatformPowerPagesCreation'; Setting = 'disablePortalsCreationByNonAdminUsers'; Nested = $false }
        @{ Check = 'Test-MtCisaPowerPlatformShareWithEveryoneDisabled'; Setting = 'disableShareWithEveryone'; Nested = $true }
    )
}

BeforeAll {
    Import-Module (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', 'Maester.psd1') -Force
    $script:testTokenKey = [byte[]](0..15)
    $script:encryptedTestToken = '76492d1116743f0423413b16050a5345MgB8ADgAbwBvADMAWgBoAGcAYQBPAEYAMwBhAHQARgBCAEYAeQA3AHgAbQBlAFEAPQA9AHwAYwAwAGYANwBlADUAMAA1ADcANwBmAGUANABmAGMAMQAxAGIAMgAyADMANAA4ADcANQA5AGMAZAA5ADQAMwAyADEAOABjADQAOQBjAGYAOAA4ADMAZAA2AGEAZgA1ADcAMAA1ADEANABkADIANABlAGEANABhADgAOABkAGUAZQBhADAAYwAwADIAYgBiADgAMQBkAGQAMAA1AGEAMgAzAGIAYQA3ADQAMgBlAGUAMAA3AGMANQA1AGMAMwA2ADIANwA1ADgAZgBiAGUAOQBlADcAYgBlAGYAOQA2ADAAMAA4AGYAZgBkADQANAA5AGMAOQA2AGQAMQAyAGEANgA1ADQANQAwADcAMABhADkAYQAxADIAMwBhADMAMQAxAGIAZQBjADgAYgA4ADYAMgBkADIANABlAGMANgBlADcAMQA='

    if (-not (Get-Command Get-AzContext -ErrorAction SilentlyContinue)) {
        function global:Get-AzContext { }
        $script:removeAzContextStub = $true
    }
    if (-not (Get-Command Get-AzAccessToken -ErrorAction SilentlyContinue)) {
        function global:Get-AzAccessToken {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ResourceUrl', Justification = 'Stub signature only; Mock binds -ResourceUrl from it.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TenantId', Justification = 'Stub signature only; Mock binds -TenantId from it.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AsSecureString', Justification = 'Stub signature only; Mock binds -AsSecureString from it.')]
            param([string] $ResourceUrl, [string] $TenantId, [switch] $AsSecureString)
        }
        $script:removeAzAccessTokenStub = $true
    }
}

AfterAll {
    if ($script:removeAzContextStub) {
        Remove-Item -Path Function:\Get-AzContext -ErrorAction SilentlyContinue
    }
    if ($script:removeAzAccessTokenStub) {
        Remove-Item -Path Function:\Get-AzAccessToken -ErrorAction SilentlyContinue
    }
}

Describe 'Power Platform service layer' {
    BeforeEach {
        $token = ConvertTo-SecureString -String $script:encryptedTestToken -Key $script:testTokenKey
        InModuleScope Maester -Parameters @{ Token = $token } {
            param($Token)
            $__MtSession.PowerPlatformConnection = [pscustomobject]@{
                Connected = $true
                AccessToken = $Token
                ExpiresOn = [datetimeoffset]::UtcNow.AddMinutes(30)
                TenantId = '11111111-1111-1111-1111-111111111111'
                Environment = 'AzureCloud'
                ApiBaseUri = 'https://api.bap.microsoft.com'
                ResourceUrl = 'https://service.powerapps.com/'
                DataSource = 'Power Platform admin API'
            }
        }
        Mock -ModuleName Maester Get-MgContext { $null }
        Mock -ModuleName Maester Get-AzAccessToken { throw 'Get-AzAccessToken must run only in Connect-Maester.' }
    }

    It 'treats a policy stored under an environment as scoped to that environment only' {
        InModuleScope Maester {
            $__MtSession.PowerPlatformCache = @{}
        }
        Mock -ModuleName Maester Invoke-MtPowerPlatformRequest {
            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{ name = 'a'; id = '/providers/Microsoft.BusinessAppPlatform/scopes/admin/environments/Dev-1/apiPolicies/a'; properties = [pscustomobject]@{ displayName = 'Env' } }
                    [pscustomobject]@{ name = 'b'; id = '/providers/Microsoft.BusinessAppPlatform/scopes/admin/apiPolicies/b'; properties = [pscustomobject]@{ displayName = 'Tenant' } }
                )
            }
        }

        $policies = InModuleScope Maester { Get-MtPowerPlatformDlpPolicy }
        $policies[0].Scope | Should -Be 'OnlyEnvironments'
        $policies[0].Environments | Should -Be @('Dev-1')
        $policies[1].Scope | Should -Be 'AllEnvironments'
    }

    It 'rejects a DLP response without a policy collection' {
        InModuleScope Maester {
            $__MtSession.PowerPlatformCache = @{}
        }
        Mock -ModuleName Maester Invoke-MtPowerPlatformRequest { $null }

        $message = InModuleScope Maester {
            try {
                Get-MtPowerPlatformDlpPolicy
            }
            catch {
                $_.Exception.Message
            }
        }
        $message | Should -BeLike '*did not return a policy collection*'
    }

    It 'refuses to call the API when the Azure and Graph tenants differ' {
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = '22222222-2222-2222-2222-222222222222' } }

        $message = InModuleScope Maester {
            try {
                Invoke-MtPowerPlatformRequest -RelativeUri '/x'
            }
            catch {
                $_.Exception.Message
            }
        }
        $message | Should -BeLike '*does not match the Microsoft Graph tenant*'
    }

    It 'refuses to return cached Power Platform data after the Graph tenant changes' {
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = '22222222-2222-2222-2222-222222222222' } }
        $cacheEntries = @(
            @{ Getter = 'Get-MtPowerPlatformTenantSetting'; Key = 'TenantSettings' }
            @{ Getter = 'Get-MtPowerPlatformTenantIsolation'; Key = 'TenantIsolation' }
            @{ Getter = 'Get-MtPowerPlatformEnvironment'; Key = 'Environments' }
            @{ Getter = 'Get-MtPowerPlatformDlpPolicy'; Key = 'DlpPolicies' }
        )

        foreach ($cacheEntry in $cacheEntries) {
            $message = InModuleScope Maester -Parameters @{ Getter = $cacheEntry.Getter; CacheKey = $cacheEntry.Key } {
                param($Getter, $CacheKey)

                $__MtSession.PowerPlatformCache = @{}
                $__MtSession.PowerPlatformCache[$CacheKey] = [pscustomobject]@{ Tenant = 'tenant-a' }
                try {
                    & $Getter
                    throw 'The cached response was returned.'
                }
                catch {
                    $_.Exception.Message
                }
            }
            $message | Should -BeLike '*does not match the Microsoft Graph tenant*'
        }
    }

    It 'reuses cached Power Platform data while the Graph tenant is unchanged' {
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = '11111111-1111-1111-1111-111111111111' } }
        $cacheEntries = @(
            @{ Getter = 'Get-MtPowerPlatformTenantSetting'; Key = 'TenantSettings' }
            @{ Getter = 'Get-MtPowerPlatformTenantIsolation'; Key = 'TenantIsolation' }
            @{ Getter = 'Get-MtPowerPlatformEnvironment'; Key = 'Environments' }
            @{ Getter = 'Get-MtPowerPlatformDlpPolicy'; Key = 'DlpPolicies' }
        )

        foreach ($cacheEntry in $cacheEntries) {
            $result = InModuleScope Maester -Parameters @{ Getter = $cacheEntry.Getter; CacheKey = $cacheEntry.Key } {
                param($Getter, $CacheKey)

                $__MtSession.PowerPlatformCache = @{}
                $__MtSession.PowerPlatformCache[$CacheKey] = [pscustomobject]@{ Tenant = 'tenant-a' }
                & $Getter
            }
            $result.Tenant | Should -Be 'tenant-a'
        }
    }

    It 'builds the tenant isolation request from the retained connection tenant' {
        Mock -ModuleName Maester Get-AzContext {
            [pscustomobject]@{ Tenant = [pscustomobject]@{ Id = '22222222-2222-2222-2222-222222222222' } }
        }
        Mock -ModuleName Maester Invoke-MtPowerPlatformRequest { $null }

        InModuleScope Maester {
            $__MtSession.PowerPlatformCache = @{}
            $null = Get-MtPowerPlatformTenantIsolation
        }

        Should -Invoke Get-AzContext -ModuleName Maester -Exactly -Times 0
        Should -Invoke Invoke-MtPowerPlatformRequest -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
            $RelativeUri -eq '/providers/PowerPlatform.Governance/v1/tenants/11111111-1111-1111-1111-111111111111/tenantIsolationPolicy?api-version=2020-06-01'
        }
    }

    It 'uses the connection-held token without acquiring one during the request' {
        Mock -ModuleName Maester Invoke-RestMethod {
            [pscustomobject]@{ value = @([pscustomobject]@{ name = 'setting' }) }
        }

        $result = InModuleScope Maester { Invoke-MtPowerPlatformRequest -RelativeUri '/x' }

        $result.value | Should -HaveCount 1
        Should -Invoke Get-AzAccessToken -ModuleName Maester -Exactly -Times 0
        Should -Invoke Invoke-RestMethod -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
            $Uri -eq 'https://api.bap.microsoft.com/x' -and $Token -is [securestring]
        }
    }

    It 'rejects an expired connection-held token without refreshing it' {
        InModuleScope Maester {
            $__MtSession.PowerPlatformConnection.ExpiresOn = [datetimeoffset]::UtcNow.AddMinutes(-1)
        }

        { InModuleScope Maester { Invoke-MtPowerPlatformRequest -RelativeUri '/x' } } | Should -Throw '*has expired*'
        Should -Invoke Get-AzAccessToken -ModuleName Maester -Exactly -Times 0
    }
}

Describe 'CISA Power Platform baseline: tenant setting <Check>' -ForEach $settingChecks {
    BeforeEach {
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'passes only when the audited setting is true' {
        foreach ($value in $true, $false) {
            Mock -ModuleName Maester Get-MtPowerPlatformTenantSetting {
                if ($Nested) {
                    [pscustomobject]@{ powerPlatform = [pscustomobject]@{ powerApps = [pscustomobject]@{ $Setting = $value } } }
                }
                else {
                    [pscustomobject]@{ $Setting = $value }
                }
            }

            $result = @(InModuleScope Maester -Parameters @{ Check = $Check } {
                    param($Check)
                    & $Check
                })
            $result | Should -HaveCount 1
            $result[0] | Should -Be $value
        }
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 2 -ParameterFilter {
            $Result -like '*| Power Platform admin API |*'
        }
    }

    It 'throws when the setting is missing' {
        Mock -ModuleName Maester Get-MtPowerPlatformTenantSetting { [pscustomobject]@{ unrelated = $true } }

        $message = InModuleScope Maester -Parameters @{ Check = $Check } {
            param($Check)
            try {
                & $Check
            }
            catch {
                $_.Exception.Message
            }
        }
        $message | Should -BeLike '*was not returned*'
    }
}

Describe 'CISA Power Platform baseline: DLP policy scope' {
    BeforeEach {
        Mock -ModuleName Maester Add-MtTestResultDetail {}
        Mock -ModuleName Maester Get-MtPowerPlatformEnvironment {
            [pscustomobject]@{ Name = 'Default-1'; DisplayName = 'Default'; IsDefault = $true; EnvironmentType = 'Default' }
            [pscustomobject]@{ Name = 'Dev'; DisplayName = 'Dev'; IsDefault = $false; EnvironmentType = 'Sandbox' }
        }
    }

    It 'fails the default environment check when no policy exists' {
        Mock -ModuleName Maester Get-MtPowerPlatformDlpPolicy { }
        InModuleScope Maester {
            Test-MtCisaPowerPlatformDefaultEnvironmentDlp | Should -BeFalse
        }
    }

    It 'passes the default environment check when an except policy does not list it' {
        Mock -ModuleName Maester Get-MtPowerPlatformDlpPolicy {
            [pscustomobject]@{ DisplayName = 'P'; Scope = 'ExceptEnvironments'; Environments = @('Dev') }
        }
        InModuleScope Maester {
            Test-MtCisaPowerPlatformDefaultEnvironmentDlp | Should -BeTrue
        }
    }

    It 'fails the non-default check when an environment is only excluded' {
        Mock -ModuleName Maester Get-MtPowerPlatformDlpPolicy {
            [pscustomobject]@{ DisplayName = 'P'; Scope = 'ExceptEnvironments'; Environments = @('Dev') }
        }
        InModuleScope Maester {
            Test-MtCisaPowerPlatformNonDefaultEnvironmentDlp | Should -BeFalse
        }
    }

    It 'passes the non-default check for an all-environments policy' {
        Mock -ModuleName Maester Get-MtPowerPlatformDlpPolicy {
            [pscustomobject]@{ DisplayName = 'P'; Scope = 'AllEnvironments'; Environments = @() }
        }
        InModuleScope Maester {
            Test-MtCisaPowerPlatformNonDefaultEnvironmentDlp | Should -BeTrue
        }
    }

    It 'passes the non-default check when a policy excludes only the default environment' {
        Mock -ModuleName Maester Get-MtPowerPlatformDlpPolicy {
            [pscustomobject]@{ DisplayName = 'P'; Scope = 'ExceptEnvironments'; Environments = @('Default-1') }
        }

        InModuleScope Maester {
            Test-MtCisaPowerPlatformNonDefaultEnvironmentDlp | Should -BeTrue
        }

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
            -not $Investigate -and $Result -like '*excluding only the default environment*'
        }
    }

    It 'investigates when no non-default environments are returned without an all-environments policy' {
        Mock -ModuleName Maester Get-MtPowerPlatformEnvironment {
            [pscustomobject]@{ Name = 'Default-1'; DisplayName = 'Default'; IsDefault = $true; EnvironmentType = 'Default' }
        }
        Mock -ModuleName Maester Get-MtPowerPlatformDlpPolicy { }

        InModuleScope Maester {
            Test-MtCisaPowerPlatformNonDefaultEnvironmentDlp | Should -BeFalse
        }

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter { $Investigate }
    }

    It 'investigates when returned environments are covered but inventory completeness is unknown' {
        Mock -ModuleName Maester Get-MtPowerPlatformDlpPolicy {
            [pscustomobject]@{ DisplayName = 'P'; Scope = 'OnlyEnvironments'; Environments = @('Dev') }
        }

        InModuleScope Maester {
            Test-MtCisaPowerPlatformNonDefaultEnvironmentDlp | Should -BeFalse
        }

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter { $Investigate }
    }

    It 'escapes tenant-controlled policy names in the default environment table' {
        Mock -ModuleName Maester Get-MtPowerPlatformDlpPolicy {
            [pscustomobject]@{ DisplayName = "Ops | [Open](https://example.test)`nInjected"; Scope = 'AllEnvironments'; Environments = @() }
        }

        InModuleScope Maester {
            Test-MtCisaPowerPlatformDefaultEnvironmentDlp | Should -BeTrue
        }

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
            $Result.Contains('| Ops \| \[Open\]\(https\://example.test\) Injected | AllEnvironments | Yes |')
        }
    }

    It 'escapes tenant-controlled environment text in the non-default environment table' {
        Mock -ModuleName Maester Get-MtPowerPlatformEnvironment {
            [pscustomobject]@{ Name = 'Default-1'; DisplayName = 'Default'; IsDefault = $true; EnvironmentType = 'Default' }
            [pscustomobject]@{ Name = 'Dev'; DisplayName = "Ops | [Open](https://example.test)`nInjected"; IsDefault = $false; EnvironmentType = 'Sandbox | Custom' }
        }
        Mock -ModuleName Maester Get-MtPowerPlatformDlpPolicy { }

        InModuleScope Maester {
            Test-MtCisaPowerPlatformNonDefaultEnvironmentDlp | Should -BeFalse
        }

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
            $Result.Contains('| Ops \| \[Open\]\(https\://example.test\) Injected | Sandbox \| Custom | No |')
        }
    }
}

Describe 'CISA Power Platform baseline: tenant isolation' {
    BeforeEach {
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'fails when the policy was never configured' {
        Mock -ModuleName Maester Get-MtPowerPlatformTenantIsolation { $null }
        InModuleScope Maester {
            Test-MtCisaPowerPlatformTenantIsolationEnabled | Should -BeFalse
        }
    }

    It 'passes only when isDisabled is false' {
        Mock -ModuleName Maester Get-MtPowerPlatformTenantIsolation {
            [pscustomobject]@{ properties = [pscustomobject]@{ isDisabled = $false; allowedTenants = @() } }
        }
        InModuleScope Maester {
            Test-MtCisaPowerPlatformTenantIsolationEnabled | Should -BeTrue
        }
        Mock -ModuleName Maester Get-MtPowerPlatformTenantIsolation {
            [pscustomobject]@{ properties = [pscustomobject]@{ isDisabled = $true } }
        }
        InModuleScope Maester {
            Test-MtCisaPowerPlatformTenantIsolationEnabled | Should -BeFalse
        }
    }

    It 'requires investigation for the allowlist review' {
        Mock -ModuleName Maester Get-MtPowerPlatformTenantIsolation { $null }
        InModuleScope Maester {
            Test-MtCisaPowerPlatformTenantIsolationAllowlist | Should -BeFalse
        }
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter { $Investigate }
    }

    It 'escapes tenant-controlled text in the allowlist table without changing the investigation outcome' {
        Mock -ModuleName Maester Get-MtPowerPlatformTenantIsolation {
            [pscustomobject]@{
                properties = [pscustomobject]@{
                    allowedTenants = @(
                        [pscustomobject]@{
                            tenantId = "Ops | [Open](https://example.test)`nInjected"
                            direction = [pscustomobject]@{ inbound = $true; outbound = $false }
                        }
                    )
                }
            }
        }

        InModuleScope Maester {
            Test-MtCisaPowerPlatformTenantIsolationAllowlist | Should -BeFalse
        }

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
            $Investigate -and $Result.Contains('| Ops \| \[Open\]\(https\://example.test\) Injected | True | False |')
        }
    }
}

Describe 'CISA Power Platform baseline: content security policy' {
    It 'escapes tenant-controlled environment text without changing the investigation outcome' {
        Mock -ModuleName Maester Add-MtTestResultDetail {}
        Mock -ModuleName Maester Get-MtPowerPlatformEnvironment {
            [pscustomobject]@{ DisplayName = "Ops | [Open](https://example.test)`nInjected"; EnvironmentType = 'Sandbox | Custom'; IsDefault = $false }
        }

        InModuleScope Maester {
            Test-MtCisaPowerPlatformContentSecurityPolicy | Should -BeFalse
        }

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
            $Investigate -and $Result.Contains('| Ops \| \[Open\]\(https\://example.test\) Injected | Sandbox \| Custom | False |')
        }
    }
}
