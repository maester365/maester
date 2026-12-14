Describe 'Test-MtCaEmergencyAccessExists' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        Mock -ModuleName Maester Get-MtLicenseInformation { return "P1" }
        # Keep the tests off Microsoft Graph; tests that need display names mock Invoke-MtGraphRequest again
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $null }

        # Test user and group IDs
        $script:emergencyUserId1 = "11111111-1111-1111-1111-111111111111"
        $script:emergencyUserId2 = "22222222-2222-2222-2222-222222222222"
        $script:emergencyGroupId1 = "33333333-3333-3333-3333-333333333333"
        $script:emergencyGroupId2 = "44444444-4444-4444-4444-444444444444"

        function Get-PolicyWithNoExclusions {
            $policyJson = @"
[
    {
        "id": "policy1",
        "displayName": "Policy Without Exclusions",
        "state": "enabled",
        "conditions": {
            "applications": {
                "includeApplications": ["All"]
            },
            "users": {
                "includeUsers": ["All"],
                "excludeUsers": [],
                "excludeGroups": []
            }
        }
    }
]
"@
            return $policyJson | ConvertFrom-Json
        }

        function Get-PolicyWithUserExclusion {
            param([string[]]$UserIds)
            $excludeUsers = ($UserIds | ForEach-Object { "`"$_`"" }) -join ","
            $policyJson = @"
[
    {
        "id": "policy1",
        "displayName": "Policy With User Exclusion",
        "state": "enabled",
        "conditions": {
            "applications": {
                "includeApplications": ["All"]
            },
            "users": {
                "includeUsers": ["All"],
                "excludeUsers": [$excludeUsers],
                "excludeGroups": []
            }
        }
    }
]
"@
            return $policyJson | ConvertFrom-Json
        }

        function Get-PolicyWithGroupExclusion {
            param([string[]]$GroupIds)
            $excludeGroups = ($GroupIds | ForEach-Object { "`"$_`"" }) -join ","
            $policyJson = @"
[
    {
        "id": "policy1",
        "displayName": "Policy With Group Exclusion",
        "state": "enabled",
        "conditions": {
            "applications": {
                "includeApplications": ["All"]
            },
            "users": {
                "includeUsers": ["All"],
                "excludeUsers": [],
                "excludeGroups": [$excludeGroups]
            }
        }
    }
]
"@
            return $policyJson | ConvertFrom-Json
        }

        function Get-PolicyWithUserAndGroupExclusion {
            param([string[]]$UserIds, [string[]]$GroupIds)
            $excludeUsers = ($UserIds | ForEach-Object { "`"$_`"" }) -join ","
            $excludeGroups = ($GroupIds | ForEach-Object { "`"$_`"" }) -join ","
            $policyJson = @"
[
    {
        "id": "policy1",
        "displayName": "Policy With User and Group Exclusion",
        "state": "enabled",
        "conditions": {
            "applications": {
                "includeApplications": ["All"]
            },
            "users": {
                "includeUsers": ["All"],
                "excludeUsers": [$excludeUsers],
                "excludeGroups": [$excludeGroups]
            }
        }
    }
]
"@
            return $policyJson | ConvertFrom-Json
        }

        function Get-MultiplePoliciesMixedExclusions {
            param([string[]]$UserIds, [string[]]$GroupIds)
            $excludeUsers = ($UserIds | ForEach-Object { "`"$_`"" }) -join ","
            $excludeGroups = ($GroupIds | ForEach-Object { "`"$_`"" }) -join ","
            $policyJson = @"
[
    {
        "id": "policy1",
        "displayName": "Policy 1 - Full Exclusions",
        "state": "enabled",
        "conditions": {
            "applications": {
                "includeApplications": ["All"]
            },
            "users": {
                "includeUsers": ["All"],
                "excludeUsers": [$excludeUsers],
                "excludeGroups": [$excludeGroups]
            }
        }
    },
    {
        "id": "policy2",
        "displayName": "Policy 2 - Missing Exclusions",
        "state": "enabled",
        "conditions": {
            "applications": {
                "includeApplications": ["All"]
            },
            "users": {
                "includeUsers": ["All"],
                "excludeUsers": [],
                "excludeGroups": []
            }
        }
    }
]
"@
            return $policyJson | ConvertFrom-Json
        }

        function Get-PolicyAgentIdentity {
            $policyJson = @"
[
    {
        "id": "policy-agent",
        "displayName": "Block Agent Identities",
        "state": "enabled",
        "conditions": {
            "applications": {
                "includeApplications": ["All"]
            },
            "users": {
                "includeUsers": ["None"],
                "excludeUsers": [],
                "excludeGroups": []
            },
            "clientApplications": {
                "includeServicePrincipals": [],
                "includeAgentIdServicePrincipals": ["All"],
                "excludeServicePrincipals": []
            }
        }
    }
]
"@
            return $policyJson | ConvertFrom-Json
        }

        # Shape of a policy that targets agent users, as Graph beta returns it: the agents condition holds the
        # target and users.includeUsers is "None"
        function Get-PolicyAgentUser {
            param([string[]]$AgentUserIds = @('All'))
            $includeAgentUsers = ($AgentUserIds | ForEach-Object { "`"$_`"" }) -join ","
            $policyJson = @"
[
    {
        "id": "policy-agent-user",
        "displayName": "Block Risky Agent Users",
        "state": "enabled",
        "conditions": {
            "applications": {
                "includeApplications": ["All"]
            },
            "users": {
                "includeUsers": ["None"],
                "excludeUsers": [],
                "excludeGroups": []
            },
            "agents": {
                "includeAgentUsers": [$includeAgentUsers],
                "excludeAgentUsers": [],
                "agentFilter": null
            }
        }
    }
]
"@
            return $policyJson | ConvertFrom-Json
        }

        function Get-PolicyServicePrincipal {
            $policyJson = @"
[
    {
        "id": "policy-sp",
        "displayName": "Block Service Principals",
        "state": "enabled",
        "conditions": {
            "applications": {
                "includeApplications": ["All"]
            },
            "users": {
                "includeUsers": ["None"],
                "excludeUsers": [],
                "excludeGroups": []
            },
            "clientApplications": {
                "includeServicePrincipals": ["All"],
                "includeAgentIdServicePrincipals": [],
                "excludeServicePrincipals": []
            }
        }
    }
]
"@
            return $policyJson | ConvertFrom-Json
        }
    }

    Context "No emergency access config defined (auto-detection mode)" {

        It 'Should pass when a user is excluded from all policies (auto-detected)' {
            $policy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Get-MtSetting { return $null }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should pass when a group is excluded from all policies (auto-detected)' {
            $policy = Get-PolicyWithGroupExclusion -GroupIds @($emergencyGroupId1)

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Get-MtSetting { return $null }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should name the detected account, not the failure text, when it passes (auto-detected)' {
            $policy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $script:capturedResult = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @{ id = $emergencyUserId1; displayName = 'Emergency User 1' } }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result)
                $script:capturedResult = $Result
            }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
            $script:capturedResult | Should -BeLike "Well done. All Conditional Access policies exclude or explicitly include the automatically detected emergency access user:*Emergency User 1 ($emergencyUserId1)*"
            $script:capturedResult | Should -Not -BeLike "*don't have the emergency access*"
            $script:capturedResult | Should -Not -BeLike '*%TestResult%*'
        }

        It 'Should still pass and show the ID when the display name cannot be read (auto-detected)' {
            $policy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $script:capturedResult = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Request_ResourceNotFound' }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result)
                $script:capturedResult = $Result
            }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
            $script:capturedResult | Should -BeLike "*user: $emergencyUserId1*"
        }

        It 'Should list the policies that miss the detected account when it fails (auto-detected)' {
            $policies = Get-MultiplePoliciesMixedExclusions -UserIds @($emergencyUserId1) -GroupIds @()
            $script:capturedResult = $null
            $script:capturedObjects = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @{ id = $emergencyUserId1; displayName = 'Emergency User 1' } }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result, $GraphObjects)
                $script:capturedResult = $Result
                $script:capturedObjects = $GraphObjects
            }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            $script:capturedResult | Should -BeLike "*Automatically detected emergency access*Emergency User 1 ($emergencyUserId1)*"
            $script:capturedResult | Should -BeLike "*could block the emergency access user*"
            @($script:capturedObjects).displayName | Should -Be 'Policy 2 - Missing Exclusions'
        }

        It 'Should not take GuestsOrExternalUsers for an emergency access account (auto-detected)' {
            $policy = Get-PolicyWithUserExclusion -UserIds @('GuestsOrExternalUsers')
            $script:capturedResult = $null
            $script:capturedObjects = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result, $GraphObjects)
                $script:capturedResult = $Result
                $script:capturedObjects = $GraphObjects
            }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            $script:capturedResult | Should -Not -BeLike '*GuestsOrExternalUsers*'
            # Nothing was detected, so the result must not name a type
            $script:capturedResult | Should -BeLike 'No emergency access account or group could be detected:*'
            $script:capturedResult | Should -Not -BeLike '*emergency access group*'
            @($script:capturedObjects).displayName | Should -Be 'Policy With User Exclusion'
        }

        It 'Should not name a type when no policy excludes a specific user or group (auto-detected)' {
            $policy = Get-PolicyWithNoExclusions
            $script:capturedResult = $null
            $script:capturedObjects = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result, $GraphObjects)
                $script:capturedResult = $Result
                $script:capturedObjects = $GraphObjects
            }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            $script:capturedResult | Should -BeExactly "No emergency access account or group could be detected: none of these Conditional Access policies excludes a specific user or group.`n`n%TestResult%"
            @($script:capturedObjects).displayName | Should -Be 'Policy Without Exclusions'
        }

        It 'Should say no user-targeted policy was found, with no placeholder, when there is no policy (auto-detected)' {
            $script:capturedResult = $null
            $script:capturedObjects = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return @() }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result, $GraphObjects)
                $script:capturedResult = $Result
                $script:capturedObjects = $GraphObjects
            }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            $script:capturedResult | Should -BeExactly 'No user-targeted Conditional Access policy was found, so no emergency access account or group could be detected.'
            $script:capturedObjects | Should -BeNullOrEmpty
        }

        It 'Should say no user-targeted policy was found when only an Agent Identity policy exists (auto-detected)' {
            $policy = Get-PolicyAgentIdentity
            $script:capturedResult = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result)
                $script:capturedResult = $Result
            }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            $script:capturedResult | Should -BeExactly 'No user-targeted Conditional Access policy was found, so no emergency access account or group could be detected.'
        }

        It 'Should check the excluded account, not GuestsOrExternalUsers, when policies exclude both (auto-detected)' {
            $policies = @(
                Get-PolicyWithUserAndGroupExclusion -UserIds @('GuestsOrExternalUsers', $emergencyUserId1) -GroupIds @()
                Get-PolicyWithUserExclusion -UserIds @('GuestsOrExternalUsers')
            )
            $script:capturedResult = $null
            $script:capturedObjects = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @{ id = $emergencyUserId1; displayName = 'Emergency User 1' } }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result, $GraphObjects)
                $script:capturedResult = $Result
                $script:capturedObjects = $GraphObjects
            }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            $script:capturedResult | Should -BeLike "*Emergency User 1 ($emergencyUserId1)*"
            @($script:capturedObjects).displayName | Should -Be 'Policy With User Exclusion'
        }
    }

    Context 'Policies explicitly targeting emergency access' {
        It 'Reports only the policy with neither an inclusion nor an exclusion in <Mode> mode' -TestCases @(
            @{ Mode = 'auto-detection'; Configured = $false }
            @{ Mode = 'configured'; Configured = $true }
        ) {
            $ExcludedPolicy = Get-PolicyWithGroupExclusion -GroupIds @($emergencyGroupId1)
            $IncludedPolicy = Get-PolicyWithNoExclusions
            $IncludedPolicy.id = 'policy2'
            $IncludedPolicy.displayName = 'Emergency Access Policy'
            $IncludedPolicy.conditions.users.includeUsers = @()
            $IncludedPolicy.conditions.users | Add-Member -NotePropertyName includeGroups -NotePropertyValue @($emergencyGroupId1)
            $IncludedPolicy | Add-Member -NotePropertyName grantControls -NotePropertyValue ([pscustomobject]@{ operator = 'OR'; builtInControls = @(); authenticationStrength = [pscustomobject]@{ id = '00000000-0000-0000-0000-000000000004' } })

            $Policies = @($ExcludedPolicy, $IncludedPolicy)
            $Config = if ($Configured) { @{ Id = $emergencyGroupId1; Type = 'Group' } }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $Policies }
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @{ id = $emergencyGroupId1; displayName = 'Emergency Group' } }
            Mock -ModuleName Maester Add-MtTestResultDetail {}

            InModuleScope Maester -Parameters @{ C = $Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue

            $UncoveredPolicy = Get-PolicyWithNoExclusions
            $UncoveredPolicy.id = 'policy3'
            $Policies += $UncoveredPolicy
            InModuleScope Maester -Parameters @{ C = $Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
                @($GraphObjects).Count -eq 1 -and $GraphObjects.id -eq 'policy3'
            }
        }

        It 'Reports a Block policy that includes instead of excludes emergency access in <Mode> mode' -TestCases @(
            @{ Mode = 'auto-detection'; Configured = $false }
            @{ Mode = 'configured'; Configured = $true }
        ) {
            $ExcludedPolicy = Get-PolicyWithGroupExclusion -GroupIds @($emergencyGroupId1)
            $BlockPolicy = Get-PolicyWithNoExclusions
            $BlockPolicy.id = 'policy2'
            $BlockPolicy.displayName = 'Block Emergency Access'
            $BlockPolicy.conditions.users.includeUsers = @()
            $BlockPolicy.conditions.users | Add-Member -NotePropertyName includeGroups -NotePropertyValue @($emergencyGroupId1)
            $BlockPolicy | Add-Member -NotePropertyName grantControls -NotePropertyValue ([pscustomobject]@{ operator = 'OR'; builtInControls = @('block') })

            $Policies = @($ExcludedPolicy, $BlockPolicy)
            $Config = if ($Configured) { @{ Id = $emergencyGroupId1; Type = 'Group' } }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $Policies }
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @{ id = $emergencyGroupId1; displayName = 'Emergency Group' } }
            Mock -ModuleName Maester Add-MtTestResultDetail {}

            InModuleScope Maester -Parameters @{ C = $Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
                @($GraphObjects).Count -eq 1 -and $GraphObjects.id -eq 'policy2'
            }

            # The same inclusion passes once the policy requires MFA instead of blocking access
            $BlockPolicy.grantControls.builtInControls = @('mfa')
            InModuleScope Maester -Parameters @{ C = $Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Reports a policy that includes the emergency access group next to another group in <Mode> mode' -TestCases @(
            @{ Mode = 'auto-detection'; Configured = $false }
            @{ Mode = 'configured'; Configured = $true }
        ) {
            $ExcludedPolicy = Get-PolicyWithGroupExclusion -GroupIds @($emergencyGroupId1)
            $SharedPolicy = Get-PolicyWithNoExclusions
            $SharedPolicy.id = 'policy2'
            $SharedPolicy.displayName = 'Require MFA for emergency access and admins'
            $SharedPolicy.conditions.users.includeUsers = @()
            $SharedPolicy.conditions.users | Add-Member -NotePropertyName includeGroups -NotePropertyValue @($emergencyGroupId1, $emergencyGroupId2)
            $SharedPolicy | Add-Member -NotePropertyName grantControls -NotePropertyValue ([pscustomobject]@{ operator = 'OR'; builtInControls = @('mfa') })

            $Policies = @($ExcludedPolicy, $SharedPolicy)
            $Config = if ($Configured) { @{ Id = $emergencyGroupId1; Type = 'Group' } }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $Policies }
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @{ id = $emergencyGroupId1; displayName = 'Emergency Group' } }
            Mock -ModuleName Maester Add-MtTestResultDetail {}

            # The emergency access group next to another group fails, even though the policy only asks for MFA
            InModuleScope Maester -Parameters @{ C = $Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
                @($GraphObjects).Count -eq 1 -and $GraphObjects.id -eq 'policy2'
            }

            # The same policy passes once it targets only the emergency access group
            $SharedPolicy.conditions.users.includeGroups = @($emergencyGroupId1)
            InModuleScope Maester -Parameters @{ C = $Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Reports a dedicated emergency access policy that requires a compliant device in <Mode> mode' -TestCases @(
            @{ Mode = 'auto-detection'; Configured = $false }
            @{ Mode = 'configured'; Configured = $true }
        ) {
            $ExcludedPolicy = Get-PolicyWithGroupExclusion -GroupIds @($emergencyGroupId1)
            $DevicePolicy = Get-PolicyWithNoExclusions
            $DevicePolicy.id = 'policy2'
            $DevicePolicy.displayName = 'Require a compliant device for emergency access'
            $DevicePolicy.conditions.users.includeUsers = @()
            $DevicePolicy.conditions.users | Add-Member -NotePropertyName includeGroups -NotePropertyValue @($emergencyGroupId1)
            $DevicePolicy | Add-Member -NotePropertyName grantControls -NotePropertyValue ([pscustomobject]@{ operator = 'AND'; builtInControls = @('mfa', 'compliantDevice') })

            $Policies = @($ExcludedPolicy, $DevicePolicy)
            $Config = if ($Configured) { @{ Id = $emergencyGroupId1; Type = 'Group' } }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $Policies }
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @{ id = $emergencyGroupId1; displayName = 'Emergency Group' } }
            Mock -ModuleName Maester Add-MtTestResultDetail {}

            InModuleScope Maester -Parameters @{ C = $Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
                @($GraphObjects).Count -eq 1 -and $GraphObjects.id -eq 'policy2'
            }

            # The same policy passes once it asks only for MFA
            $DevicePolicy.grantControls.builtInControls = @('mfa')
            InModuleScope Maester -Parameters @{ C = $Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }
    }

    Context "Single user configured as emergency access" {

        BeforeEach {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                param($RelativeUri)
                if ($RelativeUri -like "users/*") {
                    return @{ id = $emergencyUserId1; displayName = "Emergency User 1" }
                }
            }
        }

        It 'Should pass when configured user is excluded from all policies' {
            $policy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $config = @(@{ Id = $emergencyUserId1; Type = "User" })

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should fail when configured user is NOT excluded from policy' {
            $policy = Get-PolicyWithNoExclusions
            $config = @(@{ Id = $emergencyUserId1; Type = "User" })

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }

        It 'Should fail when a different user is excluded but not the configured one' {
            $policy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId2)
            $config = @(@{ Id = $emergencyUserId1; Type = "User" })

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }
    }

    Context "Configured users that count through group membership" {

        BeforeAll {
            $breakGlassGroupId = '99999999-9999-9999-9999-999999999999'
            function New-BgGroupPolicy([string]$GroupId) {
                [pscustomobject]@{
                    id = 'bgpolicy'; displayName = 'BG MFA'; state = 'enabled'
                    conditions = [pscustomobject]@{
                        applications = [pscustomobject]@{ includeApplications = @('All') }
                        users = [pscustomobject]@{ includeUsers = @(); includeGroups = @($GroupId); includeRoles = @(); excludeUsers = @(); excludeGroups = @() }
                    }
                    grantControls = [pscustomobject]@{ builtInControls = @('mfa') }
                }
            }
        }

        BeforeEach {
            Mock -ModuleName Maester Add-MtTestResultDetail {}
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                param($RelativeUri)
                if ($RelativeUri -like 'users/*/transitiveMemberOf') { return @(@{ id = $breakGlassGroupId }) }
                if ($RelativeUri -like 'groups/*/transitiveMembers') { return $script:GroupMembers }
                if ($RelativeUri -eq "users/$emergencyUserId1") { return @{ id = $emergencyUserId1; displayName = 'BG 1' } }
                if ($RelativeUri -eq "users/$emergencyUserId2") { return @{ id = $emergencyUserId2; displayName = 'BG 2' } }
            }
            $script:GroupMembers = @(@{ id = $emergencyUserId1 }, @{ id = $emergencyUserId2 })
            $script:Config = @(@{ Id = $emergencyUserId1; Type = 'User' }, @{ Id = $emergencyUserId2; Type = 'User' })
        }

        It 'passes when policies exclude the users through a group' {
            $policy = Get-PolicyWithGroupExclusion -GroupIds @($breakGlassGroupId)
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            InModuleScope Maester -Parameters @{ C = $script:Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'passes when a dedicated MFA policy includes a group of only the configured users' {
            $policy = New-BgGroupPolicy -GroupId $breakGlassGroupId
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            InModuleScope Maester -Parameters @{ C = $script:Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'fails when the included group also holds another user' {
            $script:GroupMembers = @(@{ id = $emergencyUserId1 }, @{ id = $emergencyUserId2 }, @{ id = '12121212-1212-1212-1212-121212121212' })
            $policy = New-BgGroupPolicy -GroupId $breakGlassGroupId
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            InModuleScope Maester -Parameters @{ C = $script:Config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }
    }

    Context "Single group configured as emergency access" {

        BeforeEach {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                param($RelativeUri)
                if ($RelativeUri -like "groups/*") {
                    return @{ id = $emergencyGroupId1; displayName = "Emergency Group 1" }
                }
            }
        }

        It 'Should pass when configured group is excluded from all policies' {
            $policy = Get-PolicyWithGroupExclusion -GroupIds @($emergencyGroupId1)
            $config = @(@{ Id = $emergencyGroupId1; Type = "Group" })

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should fail when configured group is NOT excluded from policy' {
            $policy = Get-PolicyWithNoExclusions
            $config = @(@{ Id = $emergencyGroupId1; Type = "Group" })

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }

        It 'Should fail when a different group is excluded but not the configured one' {
            $policy = Get-PolicyWithGroupExclusion -GroupIds @($emergencyGroupId2)
            $config = @(@{ Id = $emergencyGroupId1; Type = "Group" })

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }
    }

    Context "Both user and group configured as emergency access" {

        BeforeEach {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                param($RelativeUri)
                if ($RelativeUri -like "users/*") {
                    return @{ id = $emergencyUserId1; displayName = "Emergency User 1" }
                }
                if ($RelativeUri -like "groups/*") {
                    return @{ id = $emergencyGroupId1; displayName = "Emergency Group 1" }
                }
            }
        }

        It 'Should pass when both configured user AND group are excluded from all policies' {
            $policy = Get-PolicyWithUserAndGroupExclusion -UserIds @($emergencyUserId1) -GroupIds @($emergencyGroupId1)
            $config = @(
                @{ Id = $emergencyUserId1; Type = "User" },
                @{ Id = $emergencyGroupId1; Type = "Group" }
            )

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should fail when only the user is excluded but not the group' {
            $policy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $config = @(
                @{ Id = $emergencyUserId1; Type = "User" },
                @{ Id = $emergencyGroupId1; Type = "Group" }
            )

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }

        It 'Should fail when only the group is excluded but not the user' {
            $policy = Get-PolicyWithGroupExclusion -GroupIds @($emergencyGroupId1)
            $config = @(
                @{ Id = $emergencyUserId1; Type = "User" },
                @{ Id = $emergencyGroupId1; Type = "Group" }
            )

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }

        It 'Should fail when neither user nor group is excluded' {
            $policy = Get-PolicyWithNoExclusions
            $config = @(
                @{ Id = $emergencyUserId1; Type = "User" },
                @{ Id = $emergencyGroupId1; Type = "Group" }
            )

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }
    }

    Context "Multiple policies with mixed exclusions" {

        BeforeEach {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                param($RelativeUri)
                if ($RelativeUri -like "users/*") {
                    return @{ id = $emergencyUserId1; displayName = "Emergency User 1" }
                }
                if ($RelativeUri -like "groups/*") {
                    return @{ id = $emergencyGroupId1; displayName = "Emergency Group 1" }
                }
            }
        }

        It 'Should fail when one policy has exclusions but another does not' {
            $policies = Get-MultiplePoliciesMixedExclusions -UserIds @($emergencyUserId1) -GroupIds @($emergencyGroupId1)
            $config = @(
                @{ Id = $emergencyUserId1; Type = "User" },
                @{ Id = $emergencyGroupId1; Type = "Group" }
            )

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }
    }

    Context "UPN-based configuration" {

        BeforeEach {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                param($RelativeUri)
                if ($RelativeUri -like "users/*") {
                    return @{ id = $emergencyUserId1; displayName = "Emergency User 1" }
                }
            }
        }

        It 'Should pass when user configured by UPN is excluded from all policies' {
            $policy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $config = @(@{ UserPrincipalName = "emergency@contoso.com"; Type = "User" })

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should pass when duplicate configured UPN entries resolve to one excluded user' {
            $policy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $config = @(
                @{ UserPrincipalName = "emergency@contoso.com"; Type = "User" },
                @{ UserPrincipalName = "emergency@contoso.com"; Type = "User" }
            )

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should use configured-account result text when emergency access config is present' {
            $policy = Get-PolicyWithNoExclusions
            $config = @(@{ UserPrincipalName = "emergency@contoso.com"; Type = "User" })
            $script:capturedResult = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result)
                $script:capturedResult = $Result
            }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            $script:capturedResult | Should -BeLike '*Configured emergency access accounts or groups*'
            $script:capturedResult | Should -Not -BeLike '*Automatically detected emergency access*'
        }

        It 'Should fail when configured emergency access entries cannot be resolved' {
            $policy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $config = @(@{ UserPrincipalName = "invalid-identifier"; Type = "User" })
            $script:capturedResult = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result)
                $script:capturedResult = $Result
            }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C -WarningAction SilentlyContinue } | Should -BeFalse
            $script:capturedResult | Should -BeLike '*none could be resolved*'
        }
    }

    Context "Agent Identity and Service Principal policies" {

        It 'Should return false (no emergency access detected) when only an Agent Identity policy exists (which should be ignored)' {
            $policy = Get-PolicyAgentIdentity

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Get-MtSetting { return $null }

            # Returns $false because Agent Identity policies don't apply to users and are filtered out
            # When all policies are filtered out, there are no policies to check, so no emergency access is detected
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }

        It 'Should return false (no emergency access detected) when only a Service Principal policy exists (which should be ignored)' {
            $policy = Get-PolicyServicePrincipal

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Get-MtSetting { return $null }

            # Returns $false because Service Principal policies don't apply to users and are filtered out
            # When all policies are filtered out, there are no policies to check, so no emergency access is detected
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }

        It 'Should only check user-targeted policies when both Agent Identity and user policies exist' {
            # Get both types of policies
            $agentPolicy = Get-PolicyAgentIdentity
            $userPolicy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $policies = @($agentPolicy[0], $userPolicy[0])

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
            Mock -ModuleName Maester Get-MtSetting { return $null }

            # Should pass because the Agent Identity policy is ignored and the user policy has exclusions
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should say no user-targeted policy was found when only an Agent User policy exists (auto-detected)' {
            $policy = Get-PolicyAgentUser
            $script:capturedResult = $null

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Add-MtTestResultDetail {
                param($Result)
                $script:capturedResult = $Result
            }

            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
            $script:capturedResult | Should -BeExactly 'No user-targeted Conditional Access policy was found, so no emergency access account or group could be detected.'
        }

        It 'Should only check user-targeted policies when both Agent User and user policies exist (auto-detected)' {
            $agentUserPolicy = Get-PolicyAgentUser
            $userPolicy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $policies = @($agentUserPolicy[0], $userPolicy[0])

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }

            # Should pass because the Agent User policy is ignored and the user policy excludes the account
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should not report an Agent User policy as missing the configured emergency access user' {
            $agentUserPolicy = Get-PolicyAgentUser
            $userPolicy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $policies = @($agentUserPolicy[0], $userPolicy[0])
            $config = @(@{ Id = $emergencyUserId1; Type = "User" })

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                param($RelativeUri)
                if ($RelativeUri -like "users/*") {
                    return @{ id = $emergencyUserId1; displayName = "Emergency User 1" }
                }
            }

            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should ignore a policy that targets selected agent users (auto-detected)' {
            $agentUserPolicy = Get-PolicyAgentUser -AgentUserIds @("55555555-5555-5555-5555-555555555555")
            $userPolicy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $policies = @($agentUserPolicy[0], $userPolicy[0])

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }

            # Should pass because a policy scoped to specific agent users is ignored, not only one scoped to all of them
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should ignore a policy that targets agent users by custom security attribute only (auto-detected)' {
            # Graph stores agent users picked only by attribute with an empty includeAgentUsers list and an include filter
            $agentUserPolicy = Get-PolicyAgentUser -AgentUserIds @()
            $agentUserPolicy[0].conditions.agents.agentFilter = [pscustomobject]@{ mode = 'include'; rule = 'CustomSecurityAttribute.AgentAttributes_AgentStatus -eq "Approved"' }
            $userPolicy = Get-PolicyWithUserExclusion -UserIds @($emergencyUserId1)
            $policies = @($agentUserPolicy[0], $userPolicy[0])

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }

            # Should pass because a policy that targets agent users through an attribute filter is ignored too
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'Should still check a user policy whose agents condition has no agent users' {
            $policy = Get-PolicyWithNoExclusions
            $policy[0].conditions | Add-Member -NotePropertyName agents -NotePropertyValue ([pscustomobject]@{ includeAgentUsers = @(); excludeAgentUsers = @(); agentFilter = $null })
            $config = @(@{ Id = $emergencyUserId1; Type = "User" })

            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policy }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                param($RelativeUri)
                if ($RelativeUri -like "users/*") {
                    return @{ id = $emergencyUserId1; displayName = "Emergency User 1" }
                }
            }

            # An empty agents condition doesn't target agent users, so the policy is still checked and misses the exclusion
            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }
    }
}

# Cases contributed by @julien-ly in the review of #2940
Describe 'Test-MtCaEmergencyAccessExists with emergency access accounts' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        Mock -ModuleName Maester Get-MtLicenseInformation { return 'P1' }
        Mock -ModuleName Maester Get-MtSetting { return $null }
        # Any users/<id> or groups/<id> request returns an object with that id
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            $id = ($RelativeUri -split '/')[-1]
            return [pscustomobject]@{ id = $id; displayName = "Object $id" }
        }

        $script:e1 = '11111111-1111-1111-1111-111111111111'
        $script:e2 = '22222222-2222-2222-2222-222222222222'
        $script:other = '55555555-5555-5555-5555-555555555555'

        function New-LabPolicy {
            param(
                [string] $Name,
                [string[]] $IncludeUsers = @('All'),
                [string[]] $ExcludeUsers = @(),
                [string[]] $BuiltInControls = @('mfa'),
                [string] $AuthenticationStrengthId,
                [switch] $TokenProtection
            )
            $strength = if ($AuthenticationStrengthId) { [pscustomobject]@{ id = $AuthenticationStrengthId } } else { $null }
            $session = if ($TokenProtection) { [pscustomobject]@{ secureSignInSession = [pscustomobject]@{ isEnabled = $true } } } else { $null }
            [pscustomobject]@{
                id = $Name
                displayName = $Name
                state = 'enabledForReportingButNotEnforced'
                conditions = [pscustomobject]@{
                    applications = [pscustomobject]@{ includeApplications = @('All') }
                    users = [pscustomobject]@{
                        includeUsers = $IncludeUsers
                        excludeUsers = $ExcludeUsers
                        includeGroups = @()
                        excludeGroups = @()
                        includeRoles = @()
                    }
                }
                grantControls = [pscustomobject]@{
                    operator = 'OR'
                    builtInControls = $BuiltInControls
                    customAuthenticationFactors = @()
                    termsOfUse = @()
                    authenticationStrength = $strength
                }
                sessionControls = $session
            }
        }
    }

    Context 'One emergency access account, detected automatically' {
        It 'passes with a dedicated phishing-resistant MFA policy' {
            $policies = @(
                New-LabPolicy -Name 'All users: MFA' -ExcludeUsers $e1
                New-LabPolicy -Name 'Emergency access: phishing-resistant MFA' -IncludeUsers $e1 -BuiltInControls @() -AuthenticationStrengthId '00000000-0000-0000-0000-000000000004'
            )
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'fails when the account shares an MFA policy with another user' {
            $policies = @(
                New-LabPolicy -Name 'All users: MFA' -ExcludeUsers $e1
                New-LabPolicy -Name 'Emergency access and another user: MFA' -IncludeUsers $e1, $other
            )
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }

        It 'fails when the dedicated policy requires a compliant device' {
            $policies = @(
                New-LabPolicy -Name 'All users: MFA' -ExcludeUsers $e1
                New-LabPolicy -Name 'Emergency access: compliant device' -IncludeUsers $e1 -BuiltInControls 'compliantDevice'
            )
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }

        It 'fails when the dedicated MFA policy also requires token protection' {
            $policies = @(
                New-LabPolicy -Name 'All users: MFA' -ExcludeUsers $e1
                New-LabPolicy -Name 'Emergency access: MFA with token protection' -IncludeUsers $e1 -TokenProtection
            )
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
        }
    }

    Context 'Two emergency access accounts, both excluded from the other policies' {
        It 'passes with both accounts configured' {
            $policies = @(
                New-LabPolicy -Name 'All users: MFA' -ExcludeUsers $e1, $e2
                New-LabPolicy -Name 'All users: block legacy authentication' -ExcludeUsers $e1, $e2 -BuiltInControls 'block'
                New-LabPolicy -Name 'Emergency access: phishing-resistant MFA' -IncludeUsers $e1, $e2 -BuiltInControls @() -AuthenticationStrengthId '00000000-0000-0000-0000-000000000004'
            )
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
            $config = @(@{ Id = $e1; Type = 'User' }, @{ Id = $e2; Type = 'User' })
            InModuleScope Maester -Parameters @{ C = $config } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }

        It 'passes when detected automatically' {
            $policies = @(
                New-LabPolicy -Name 'All users: MFA' -ExcludeUsers $e1, $e2
                New-LabPolicy -Name 'All users: block legacy authentication' -ExcludeUsers $e1, $e2 -BuiltInControls 'block'
                New-LabPolicy -Name 'Emergency access: phishing-resistant MFA' -IncludeUsers $e1, $e2 -BuiltInControls @() -AuthenticationStrengthId '00000000-0000-0000-0000-000000000004'
            )
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
            InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
        }
    }
}

# Tie cases contributed by @julien-ly in the review of #2940
Describe 'Test-MtCaEmergencyAccessExists with a user and a group detected automatically' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        Mock -ModuleName Maester Get-MtLicenseInformation { return 'P1' }
        Mock -ModuleName Maester Get-MtSetting { return $null }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            $id = ($RelativeUri -split '/')[-1]
            return [pscustomobject]@{ id = $id; displayName = "Object $id" }
        }

        $script:e1 = '11111111-1111-1111-1111-111111111111'
        $script:g1 = '33333333-3333-3333-3333-333333333333'
        $script:u2 = '55555555-5555-5555-5555-555555555555'
        $script:admins = '66666666-6666-6666-6666-666666666666'

        function New-TiePolicy {
            param(
                [string] $Name,
                [string[]] $IncludeUsers = @('All'),
                [string[]] $ExcludeUsers = @(),
                [string[]] $IncludeGroups = @(),
                [string[]] $ExcludeGroups = @(),
                [string[]] $BuiltInControls = @('mfa'),
                [string] $AuthenticationStrengthId
            )
            $strength = if ($AuthenticationStrengthId) { [pscustomobject]@{ id = $AuthenticationStrengthId } } else { $null }
            [pscustomobject]@{
                id = $Name
                displayName = $Name
                state = 'enabledForReportingButNotEnforced'
                conditions = [pscustomobject]@{
                    applications = [pscustomobject]@{ includeApplications = @('All') }
                    users = [pscustomobject]@{
                        includeUsers = $IncludeUsers
                        excludeUsers = $ExcludeUsers
                        includeGroups = $IncludeGroups
                        excludeGroups = $ExcludeGroups
                        includeRoles = @()
                    }
                }
                grantControls = [pscustomobject]@{
                    operator = 'OR'
                    builtInControls = $BuiltInControls
                    customAuthenticationFactors = @()
                    termsOfUse = @()
                    authenticationStrength = $strength
                }
                sessionControls = $null
            }
        }
    }

    It 'passes when a user and a group are excluded equally often and a dedicated policy includes both' {
        $policies = @(
            New-TiePolicy -Name 'All users: MFA' -ExcludeUsers $e1 -ExcludeGroups $g1
            New-TiePolicy -Name 'All users: block legacy authentication' -ExcludeUsers $e1 -ExcludeGroups $g1 -BuiltInControls 'block'
            New-TiePolicy -Name 'Emergency access: phishing-resistant MFA' -IncludeUsers $e1 -IncludeGroups $g1 -BuiltInControls @() -AuthenticationStrengthId '00000000-0000-0000-0000-000000000004'
        )
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
        InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeTrue
    }

    It 'fails when the detected user shares a phishing-resistant policy with an admins group excluded less often' {
        $policies = @(
            New-TiePolicy -Name 'All users: MFA' -ExcludeUsers $e1 -ExcludeGroups $admins
            New-TiePolicy -Name 'All users: block legacy authentication' -ExcludeUsers $e1 -BuiltInControls 'block'
            New-TiePolicy -Name 'Admins: phishing-resistant MFA' -IncludeUsers $e1 -IncludeGroups $admins -BuiltInControls @() -AuthenticationStrengthId '00000000-0000-0000-0000-000000000004'
        )
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
        InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
    }

    It 'fails when the detected group shares an MFA policy with a user excluded less often' {
        $policies = @(
            New-TiePolicy -Name 'All users: MFA' -ExcludeGroups $g1 -ExcludeUsers $u2
            New-TiePolicy -Name 'All users: block legacy authentication' -ExcludeGroups $g1 -BuiltInControls 'block'
            New-TiePolicy -Name 'Emergency access group and another user: MFA' -IncludeUsers $u2 -IncludeGroups $g1
        )
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { return $policies }
        InModuleScope Maester -Parameters @{ C = $null } { Test-MtCaEmergencyAccessExists -EmergencyAccessAccounts $C } | Should -BeFalse
    }
}
