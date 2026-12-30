BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
    $script:fixtures = Join-Path $PSScriptRoot '../fixtures/graph-replay'
}

Describe 'Unregistered devices and Conditional Access exclusions' {
    BeforeEach {
        Push-Location $TestDrive
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
    }
    AfterEach {
        $null = Disable-MtGraphFixture
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
        Pop-Location
    }

    It '<Case> returns <Expected>' -ForEach @(
        @{ Case = 'teams-ne'; Expected = 'Failed'; Detail = 'TeamsPhoneDevice' }
        @{ Case = 'teams-eq'; Expected = 'Passed' }
        @{ Case = 'broad-mfa'; Expected = 'Passed'; Detail = 'Require MFA' }
        @{ Case = 'android'; Expected = 'Failed' }
        @{ Case = 'report-only'; Expected = 'Failed' }
        @{ Case = 'disabled'; Expected = 'Failed' }
        @{ Case = 'more-groups'; Expected = 'Investigate'; Detail = 'Groups' }
        @{ Case = 'more-apps'; Expected = 'Investigate'; Detail = 'Applications' }
        @{ Case = 'persistent'; Expected = 'Investigate'; Detail = 'session controls' }
        @{ Case = 'persistent-include'; Expected = 'Passed' }
        @{ Case = 'emergency-user'; Expected = 'Passed' }
        @{ Case = 'emergency-group'; Expected = 'Passed' }
        @{ Case = 'emergency-upn'; Expected = 'Passed' }
        @{ Case = 'emergency-unreadable'; Expected = 'Investigate'; Detail = 'could not be read' }
        @{ Case = 'synchronization-role'; Expected = 'Passed' }
        @{ Case = 'same-exclusion'; Expected = 'Passed' }
        @{ Case = 'shared-target'; Expected = 'Passed' }
        @{ Case = 'excluded-target'; Expected = 'Failed' }
        @{ Case = 'other-target'; Expected = 'Failed' }
        @{ Case = 'wrong-group'; Expected = 'Failed' }
        @{ Case = 'same-role'; Expected = 'Passed' }
        @{ Case = 'all-protects-role'; Expected = 'Passed' }
        @{ Case = 'fewer-users'; Expected = 'Failed' }
        @{ Case = 'known-devices-only'; Expected = 'Failed' }
        @{ Case = 'unknown-devices-only'; Expected = 'Passed' }
        @{ Case = 'excluded-known-devices'; Expected = 'Passed' }
        @{ Case = 'two-gaps'; Expected = 'Failed' }
        @{ Case = 'disabled-source'; Expected = 'Passed' }
        @{ Case = 'report-only-source'; Expected = 'Passed' }
        @{ Case = 'none-users'; Expected = 'Passed' }
        @{ Case = 'none-apps'; Expected = 'Passed' }
        @{ Case = 'no-policies'; Expected = 'Passed' }
        @{ Case = 'strength'; Expected = 'Passed'; Detail = 'authentication strength' }
        @{ Case = 'block'; Expected = 'Passed'; Detail = 'block' }
        @{ Case = 'hybrid'; Expected = 'Passed'; Detail = 'domainJoinedDevice' }
        @{ Case = 'or-terms'; Expected = 'Failed' }
        @{ Case = 'and-terms'; Expected = 'Passed' }
        @{ Case = 'client-restriction'; Expected = 'Failed' }
        @{ Case = 'same-clients'; Expected = 'Passed' }
        @{ Case = 'modern-clients'; Expected = 'Investigate'; Detail = 'clients exchangeActiveSync, other' }
        @{ Case = 'legacy-clients-only'; Expected = 'Failed' }
        @{ Case = 'same-platform'; Expected = 'Passed' }
        @{ Case = 'one-location'; Expected = 'Failed' }
        @{ Case = 'trusted-locations'; Expected = 'Investigate'; Detail = 'locations AllTrusted' }
        @{ Case = 'same-locations'; Expected = 'Passed' }
        @{ Case = 'application-filter'; Expected = 'Failed' }
        @{ Case = 'risk-restriction'; Expected = 'Failed' }
        @{ Case = 'flow-restriction'; Expected = 'Failed' }
        @{ Case = 'unknown-rule'; Expected = 'Investigate'; Detail = '-matches' }
        @{ Case = 'empty-rule'; Expected = 'Investigate'; Detail = 'could not evaluate' }
        @{ Case = 'exact-wins'; Expected = 'Passed'; Detail = 'Exact' }
        @{ Case = 'unreadable-fallback'; Expected = 'Investigate'; Detail = 'may still apply, depending on its filter' }
        @{ Case = 'unreadable-other-users'; Expected = 'Failed'; Detail = 'could not evaluate' }
        @{ Case = 'escaped'; Expected = 'Failed' }
        @{ Case = 'plan-source'; Expected = 'Failed'; Detail = 'Plan rule' }
        @{ Case = 'plan-fallback'; Expected = 'Passed'; Detail = 'Plan rule' }
        @{ Case = 'plans-unavailable'; Expected = 'Investigate'; Detail = 'Policy plans' }
        @{ Case = 'policies-denied'; Expected = 'Skipped' }
        @{ Case = 'policies-error'; Expected = 'Error' }
        @{ Case = 'include-known-only'; Expected = 'Passed' }
        @{ Case = 'some-groups'; Expected = 'Investigate'; Detail = 'Groups' }
        @{ Case = 'only-groups'; Expected = 'Failed' }
        @{ Case = 'unrestricted-platform'; Expected = 'Passed' }
        @{ Case = 'terms-only'; Expected = 'Failed' }
        @{ Case = 'no-filter'; Expected = 'Passed' }
        @{ Case = 'plan-gap-covered'; Expected = 'Passed'; Detail = 'Plan rule' }
        @{ Case = 'bad-state'; Expected = 'Error' }
        @{ Case = 'bad-policy'; Expected = 'Error' }
        @{ Case = 'same-guest-inclusion'; Expected = 'Passed' }
        @{ Case = 'same-guest-exclusion'; Expected = 'Passed' }
        @{ Case = 'guest-subset'; Expected = 'Failed' }
        @{ Case = 'guest-superset'; Expected = 'Passed' }
        @{ Case = 'guest-excluded'; Expected = 'Failed' }
        @{ Case = 'new-guest-exclusion'; Expected = 'Investigate'; Detail = 'b2bCollaborationGuest' }
        @{ Case = 'exchange-covered'; Expected = 'Passed' }
        @{ Case = 'sharepoint-excluded'; Expected = 'Failed' }
        @{ Case = 'office-suite-larger'; Expected = 'Failed' }
        @{ Case = 'wider-risk'; Expected = 'Passed' }
        @{ Case = 'narrower-risk'; Expected = 'Failed' }
        @{ Case = 'wider-flow'; Expected = 'Passed' }
        @{ Case = 'source-group-exclusion'; Expected = 'Passed' }
        @{ Case = 'source-service-provider-exclusion'; Expected = 'Passed' }
        @{ Case = 'source-platform-exclusion'; Expected = 'Passed' }
        @{ Case = 'unrelated-exclusions'; Expected = 'Passed' }
        @{ Case = 'emergency-only'; Expected = 'Failed' }
        @{ Case = 'emergency-by-name'; Expected = 'Investigate'; Detail = 'leaves out users' }
        @{ Case = 'same-application-filter'; Expected = 'Passed' }
        @{ Case = 'excluded-application-filter'; Expected = 'Investigate'; Detail = 'applications that match its filter' }
    ) {
        $scenario = if ($Case -eq 'teams-eq') { 'ca-unregistered-covered' } else { 'ca-unregistered-excluded' }
        $copy = Join-Path $TestDrive $Case
        Copy-Item -LiteralPath "$script:fixtures/$scenario" -Destination $copy -Recurse
        $fixture = @{ Path = $TestDrive; Scenario = $Case }
        $file = Get-ChildItem "$copy/graph/get_beta_identity_conditionalaccess_policies_*.json"
        $data = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable
        $policies = $data.response.body
        $mfa, $source = $policies.value
        $scope = $mfa.conditions
        $users = $scope.users
        $filter = $source.conditions.devices.deviceFilter
        $group = $users.excludeGroups[0]
        $other = 'fa4efa4e-0000-4000-8000-000000132304'
        $accounts = @()
        $denied = @{ StatusCode = 403; Response = @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Access denied.' } } }

        # Except for the two original examples, start with a device requirement and a separate MFA policy.
        if ($Case -notlike 'teams-*') {
            $users.excludeGroups = @()
            $source.displayName = 'Require compliance on company devices'
            $source.conditions.users.includeGroups = @()
            $source.conditions.users.includeUsers = @('All')
            $source.grantControls.builtInControls = @('compliantDevice')
            $filter.rule = 'device.deviceOwnership -ne "Company"'
        }
        switch ($Case) {
            { $_ -like '*guest*' } {
                $guests = @{ guestOrExternalUserTypes = 'b2bCollaborationGuest'; externalTenants = @{ membershipKind = 'all' } }
                $subset = @{ guestOrExternalUserTypes = 'b2bCollaborationGuest'; externalTenants = @{ membershipKind = 'enumerated'; members = @($other) } }
                if ($Case -like '*-exclusion') {
                    $users.excludeGuestsOrExternalUsers = $guests
                    if ($Case -eq 'same-guest-exclusion') { $source.conditions.users.excludeGuestsOrExternalUsers = $guests }
                } else {
                    $source.conditions.users.includeUsers = @()
                    $source.conditions.users.includeGuestsOrExternalUsers = if ($Case -eq 'guest-superset') { $subset } else { $guests }
                    if ($Case -eq 'guest-excluded') {
                        $users.excludeGuestsOrExternalUsers = $guests
                    } else {
                        $users.includeUsers = @()
                        $users.includeGuestsOrExternalUsers = if ($Case -eq 'guest-subset') { $subset } else { $guests }
                    }
                }
            }
            'exchange-covered' {
                $source.conditions.applications.includeApplications = @('00000002-0000-0ff1-ce00-000000000000')
                $scope.applications.includeApplications = @('Office365')
            }
            'sharepoint-excluded' {
                $source.conditions.applications.includeApplications = @('00000003-0000-0ff1-ce00-000000000000')
                $scope.applications.excludeApplications = @('Office365')
            }
            'office-suite-larger' {
                $source.conditions.applications.includeApplications = @('Office365')
                $scope.applications.includeApplications = @('00000002-0000-0ff1-ce00-000000000000')
            }
            'include-known-only' {
                $filter.mode = 'include'
                $filter.rule = 'device.isCompliant -eq True'
                $policies.value = @($source)
            }
            { $_ -in 'some-groups', 'only-groups' } {
                $source.conditions.users.includeUsers = @()
                $source.conditions.users.includeGroups = @($group, $other)
                $users.excludeGroups = @($group)
                if ($Case -eq 'only-groups') { $users.excludeGroups += $other }
            }
            'unrestricted-platform' { $scope.platforms = @{ includePlatforms = @('all') } }
            'terms-only' { $mfa.grantControls = @{ termsOfUse = @($other) } }
            'no-filter' { $source.conditions.Remove('devices') }
            'bad-state' { $source.state = $null }
            'bad-policy' { $source.conditions = $null }
            'android' { $scope.platforms = @{ includePlatforms = @('android') } }
            'report-only' { $mfa.state = 'enabledForReportingButNotEnforced' }
            'disabled' { $mfa.state = 'disabled' }
            'more-groups' { $users.excludeGroups = @($group) }
            'more-apps' { $scope.applications.excludeApplications = @($other) }
            { $_ -like 'persistent*' } {
                $source.grantControls = $null
                $source.sessionControls = @{ persistentBrowser = @{ isEnabled = $true; mode = 'never' } }
                $filter.rule = 'device.trustType -ne "ServerAD" -or device.isCompliant -ne True'
                if ($Case -eq 'persistent-include') { $filter.mode = 'include' }
            }
            'emergency-user' { $users.excludeUsers = @($other); $accounts = @(@{ Id = $other; Type = 'User' }) }
            'emergency-group' { $users.excludeGroups = @($group); $accounts = @(@{ Id = $group; Type = 'Group' }) }
            { $_ -in 'emergency-upn', 'emergency-unreadable' } {
                $users.excludeUsers = @($other)
                $accounts = @(@{ UserPrincipalName = 'emergency@contoso.com'; Type = 'User' })
            }
            'synchronization-role' { $users.excludeRoles = @('d29b2b05-8046-44ba-8758-1e26182fcf32') }
            'same-exclusion' { $users.excludeGroups = $source.conditions.users.excludeGroups = @($group) }
            'shared-target' { $scope.applications.includeApplications = $source.conditions.applications.includeApplications = @($other) }
            'excluded-target' { $source.conditions.applications.includeApplications = $scope.applications.excludeApplications = @($other) }
            'other-target' { $scope.applications.includeApplications = @($other) }
            'wrong-group' {
                $users.includeUsers = $source.conditions.users.includeUsers = @()
                $users.includeGroups = @($group)
                $source.conditions.users.includeGroups = @($other)
            }
            { $_ -in 'same-role', 'all-protects-role' } {
                $source.conditions.users.includeUsers = @()
                $source.conditions.users.includeRoles = @($other)
                if ($Case -eq 'same-role') { $users.includeUsers = @(); $users.includeRoles = @($other) }
            }
            'fewer-users' { $users.includeUsers = @($other) }
            'known-devices-only' { $scope.devices = @{ deviceFilter = @{ mode = 'include'; rule = 'device.deviceOwnership -eq "Company"' } } }
            'unknown-devices-only' { $scope.devices = @{ deviceFilter = @{ mode = 'include'; rule = 'device.isCompliant -eq False' } } }
            'excluded-known-devices' { $scope.devices = @{ deviceFilter = @{ mode = 'exclude'; rule = 'device.isCompliant -eq True' } } }
            'two-gaps' { $scope.devices = $source.conditions.devices }
            'disabled-source' { $source.state = 'disabled'; $policies.value = @($source) }
            'report-only-source' { $source.state = 'enabledForReportingButNotEnforced'; $policies.value = @($source) }
            'none-users' { $source.conditions.users.includeUsers = @('None'); $policies.value = @($source) }
            'none-apps' { $source.conditions.applications.includeApplications = @('None'); $policies.value = @($source) }
            'no-policies' { $policies.value = @() }
            'strength' { $mfa.grantControls = @{ authenticationStrength = @{ id = $other } } }
            'block' { $mfa.grantControls.builtInControls = @('block') }
            'hybrid' { $mfa.grantControls.builtInControls = @('domainJoinedDevice') }
            { $_ -in 'or-terms', 'and-terms' } {
                $mfa.grantControls.termsOfUse = @($other)
                if ($Case -eq 'and-terms') { $mfa.grantControls.operator = 'AND' }
            }
            'client-restriction' { $scope.clientAppTypes = @('browser') }
            { $_ -in 'same-clients', 'modern-clients', 'legacy-clients-only' } {
                $scope.clientAppTypes = @('browser', 'mobileAppsAndDesktopClients')
                if ($Case -eq 'same-clients') { $source.conditions.clientAppTypes = $scope.clientAppTypes }
                if ($Case -eq 'legacy-clients-only') { $source.conditions.clientAppTypes = @('exchangeActiveSync', 'other') }
            }
            'same-platform' {
                $source.conditions.platforms = @{ includePlatforms = @('windows') }
                $scope.platforms = @{ includePlatforms = @('windows', 'macOS') }
            }
            'one-location' { $scope.locations = @{ includeLocations = @($other); excludeLocations = @() } }
            { $_ -in 'trusted-locations', 'same-locations' } {
                $scope.locations = @{ includeLocations = @('All'); excludeLocations = @('AllTrusted') }
                if ($Case -eq 'same-locations') { $source.conditions.locations = $scope.locations }
            }
            'application-filter' {
                $source.conditions.applications.includeApplications = @()
                $source.conditions.applications.applicationFilter = @{ mode = 'include'; rule = 'CustomSecurityAttribute.Apps_Tier -eq "High"' }
                $scope.applications.includeApplications = @('Office365')
            }
            'same-application-filter' {
                $source.conditions.applications.includeApplications = $scope.applications.includeApplications = @()
                $source.conditions.applications.applicationFilter = $scope.applications.applicationFilter = @{ mode = 'include'; rule = 'CustomSecurityAttribute.Apps_Tier -eq "High"' }
            }
            'excluded-application-filter' {
                $scope.applications.applicationFilter = @{ mode = 'exclude'; rule = 'CustomSecurityAttribute.Apps_Tier -eq "High"' }
            }
            'risk-restriction' { $scope.signInRiskLevels = @('high') }
            'flow-restriction' { $scope.authenticationFlows = @{ transferMethods = 'deviceCodeFlow' } }
            'wider-risk' { $source.conditions.signInRiskLevels = @('high'); $scope.signInRiskLevels = @('high', 'medium') }
            'narrower-risk' { $source.conditions.signInRiskLevels = @('high', 'medium'); $scope.signInRiskLevels = @('high') }
            'wider-flow' {
                $source.conditions.authenticationFlows = @{ transferMethods = 'deviceCodeFlow' }
                $scope.authenticationFlows = @{ transferMethods = 'deviceCodeFlow,authenticationTransfer' }
            }
            'source-group-exclusion' {
                $source.conditions.users.includeUsers = $users.includeUsers = @()
                $source.conditions.users.includeGroups = @($group, $other)
                $source.conditions.users.excludeGroups = @($other)
                $users.includeGroups = @($group)
            }
            'source-service-provider-exclusion' {
                $tenants = @{ membershipKind = 'all' }
                $source.conditions.users.includeUsers = $users.includeUsers = @()
                $source.conditions.users.includeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'b2bCollaborationGuest,serviceProvider'; externalTenants = $tenants }
                $source.conditions.users.excludeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'serviceProvider'; externalTenants = $tenants }
                $users.includeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'b2bCollaborationGuest'; externalTenants = $tenants }
            }
            'source-platform-exclusion' {
                $source.conditions.platforms = @{ includePlatforms = @('android', 'windows'); excludePlatforms = @('android') }
                $scope.platforms = @{ includePlatforms = @('windows') }
            }
            'unrelated-exclusions' {
                $source.conditions.applications.includeApplications = @('00000002-0000-0ff1-ce00-000000000000')
                $source.conditions.platforms = @{ includePlatforms = @('windows') }
                $scope.applications.excludeApplications = @($other)
                $scope.platforms = @{ includePlatforms = @('all'); excludePlatforms = @('android') }
            }
            { $_ -in 'emergency-only', 'emergency-by-name' } {
                $source.conditions.users.includeUsers = @($other)
                if ($Case -eq 'emergency-by-name') { $source.conditions.users.includeGroups = @($group) }
                $users.excludeUsers = @($other)
                $accounts = @(@{ Id = $other; Type = 'User' })
            }
            'unknown-rule' { $filter.rule = 'device.displayName -matches "LAB"' }
            'empty-rule' { $filter.rule = '' }
            'exact-wins' {
                $exact = $mfa | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
                $exact.id = $other
                $exact.displayName = 'Exact'
                $users.excludeGroups = @($group)
                $policies.value += $exact
            }
            { $_ -like 'unreadable-*' } {
                $scope.devices = @{ deviceFilter = @{ mode = 'exclude'; rule = '(' } }
                if ($Case -eq 'unreadable-other-users') { $users.includeUsers = @($other) }
            }
            'escaped' {
                $source.displayName = '[A] | *B*'
                $filter.rule = 'device.displayName -ne "X|Y"'
                $policies.value = @($source)
            }
            { $_ -in 'plan-source', 'plan-fallback', 'plan-gap-covered' } {
                $policy = if ($Case -eq 'plan-fallback') { $mfa } else { $source }
                $policies.value = @()
                if ($Case -eq 'plan-fallback') { $policies.value = @($source) }
                if ($Case -eq 'plan-gap-covered') { $policies.value = @($mfa) }
                $plan = @{ id = $other; displayName = 'Baseline'; sharedConditions = @{ users = $policy.conditions.users } }
                $policy.conditions.Remove('users')
                $rule = @{
                    id = $policy.id; displayName = 'Plan rule'; state = 'enabled'
                    conditions = $policy.conditions; controls = @{ grantControls = $policy.grantControls }
                }
                $null = New-MtGraphFixture @fixture -Uri 'beta/identity/conditionalAccess/plans' -Response @{ value = @($plan) }
                $null = New-MtGraphFixture @fixture -Uri "beta/identity/conditionalAccess/plans/$other/rules" -Response @{ value = @($rule) }
            }
            'plans-unavailable' { $null = New-MtGraphFixture @fixture -Uri 'beta/identity/conditionalAccess/plans' @denied }
        }
        $select = '?$select=id,displayName'
        if ($Case -in 'emergency-user', 'emergency-only', 'emergency-by-name') { $null = New-MtGraphFixture @fixture -Uri "v1.0/users/$other$select" -Response @{ id = $other; displayName = 'Emergency user' } }
        if ($Case -eq 'emergency-group') { $null = New-MtGraphFixture @fixture -Uri "v1.0/groups/$group$select" -Response @{ id = $group; displayName = 'Emergency group' } }
        if ($Case -eq 'emergency-upn') { $null = New-MtGraphFixture @fixture -Uri "v1.0/users/emergency@contoso.com$select" -Response @{ id = $other; displayName = 'Emergency user' } }
        if ($Case -eq 'emergency-unreadable') { $null = New-MtGraphFixture @fixture -Uri "v1.0/users/emergency@contoso.com$select" @denied }
        if ($Case -eq 'policies-denied') {
            $null = New-MtGraphFixture @fixture -Uri $data.request.uri @denied
        } elseif ($Case -eq 'policies-error') {
            $null = New-MtGraphFixture @fixture -Uri $data.request.uri -StatusCode 503 -Response @{ error = @{ code = 'ServiceUnavailable'; message = 'Unavailable.' } }
        } else {
            $null = New-MtGraphFixture @fixture -Uri $data.request.uri -Response $policies
        }
        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $config = @{ GlobalSettings = @{ EmergencyAccessAccounts = $accounts } }
        $row = Invoke-MtTest -Id MT.1323 -Config $config -WarningAction SilentlyContinue
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        $row.Result | Should -Be $Expected
        $message = $row.ResultDetail.TestResult
        if ($Detail) { $message | Should -Match $Detail }
        if ($Expected -eq 'Passed') { $message.TrimStart() | Should -Match '^Well done\.' }
        if ($Case -eq 'broad-mfa') {
            foreach ($text in $source.displayName, $filter.rule, 'compliantDevice', 'mfa') {
                $message | Should -Match ([regex]::Escape($text))
            }
        }
        if ($Case -eq 'escaped') {
            $message | Should -Match ([regex]::Escape('\[A\] \| \*B\*'))
            $message | Should -Match ([regex]::Escape('X\|Y'))
        }
        if ($Case -eq 'more-groups') { $message | Should -Match $group }
        if ($Case -eq 'more-apps') { $message | Should -Match $other }
    }
}
