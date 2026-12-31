Describe 'Test-MtCaGap (MT.1036)' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # The native-test function is not exported; reach it the same way the other native tests do.
        Use-MtModuleFunction -Name Test-MtCaGap

        $script:BreakGlassUser = '11111111-1111-1111-1111-111111111111'
        $script:AgentIdentity = '22222222-2222-2222-2222-222222222222'
        $script:AgentUser = '33333333-3333-3333-3333-333333333333'

        # Builds a Conditional Access policy the way Graph beta returns it.
        function Get-TestPolicy {
            param(
                [string]$Name,
                [string]$State = 'enabled',
                [string[]]$IncludeUsers = @(),
                [string[]]$ExcludeUsers = @(),
                [string[]]$IncludeAgentIdServicePrincipals,
                [string[]]$ExcludeAgentIdServicePrincipals,
                [string[]]$IncludeAgentUsers,
                [string[]]$ExcludeAgentUsers,
                [string[]]$ExcludeGroups = @(),
                [string[]]$ExcludeRoles = @(),
                [object]$IncludeGuests,
                [object]$ExcludeGuests,
                [object]$DeviceFilter,
                [object]$ApplicationFilter,
                [object]$ServicePrincipalFilter,
                [object]$AgentIdentityFilter,
                [object]$AgentUserFilter,
                [string[]]$BuiltInControls = @()
            )
            $clientApplications = $null
            if ($PSBoundParameters.ContainsKey('IncludeAgentIdServicePrincipals') -or $PSBoundParameters.ContainsKey('ExcludeAgentIdServicePrincipals') -or $ServicePrincipalFilter -or $AgentIdentityFilter) {
                $clientApplications = [pscustomobject]@{
                    includeServicePrincipals        = @()
                    excludeServicePrincipals        = @()
                    servicePrincipalFilter          = $ServicePrincipalFilter
                    includeAgentIdServicePrincipals = @($IncludeAgentIdServicePrincipals)
                    excludeAgentIdServicePrincipals = @($ExcludeAgentIdServicePrincipals)
                    agentIdServicePrincipalFilter   = $AgentIdentityFilter
                }
            }
            $agents = $null
            if ($PSBoundParameters.ContainsKey('IncludeAgentUsers') -or $PSBoundParameters.ContainsKey('ExcludeAgentUsers') -or $AgentUserFilter) {
                $agents = [pscustomobject]@{
                    includeAgentUsers = @($IncludeAgentUsers)
                    excludeAgentUsers = @($ExcludeAgentUsers)
                    agentFilter       = $AgentUserFilter
                }
            }
            $devices = if ($DeviceFilter) { [pscustomobject]@{ deviceFilter = $DeviceFilter } } else { $null }
            [pscustomobject]@{
                id          = [guid]::NewGuid().Guid
                displayName = $Name
                state         = $State
                grantControls = [pscustomobject]@{ operator = 'OR'; builtInControls = @($BuiltInControls) }
                conditions  = [pscustomobject]@{
                    users              = [pscustomobject]@{
                        includeUsers  = @($IncludeUsers)
                        excludeUsers  = @($ExcludeUsers)
                        includeGroups = @()
                        excludeGroups = @($ExcludeGroups)
                        includeRoles  = @()
                        excludeRoles  = @($ExcludeRoles)
                        includeGuestsOrExternalUsers = $IncludeGuests
                        excludeGuestsOrExternalUsers = $ExcludeGuests
                    }
                    applications       = [pscustomobject]@{ includeApplications = @('All'); excludeApplications = @(); applicationFilter = $ApplicationFilter }
                    clientApplications = $clientApplications
                    agents             = $agents
                    devices            = $devices
                    locations          = $null
                    platforms          = $null
                }
            }
        }

        # Builds a guest or external user condition the way Graph beta returns it: all external tenants, or the listed ones.
        function Get-TestGuestCondition {
            param(
                [string[]]$Types,
                [string[]]$Tenants
            )
            $externalTenants = if ($Tenants) {
                [pscustomobject]@{ '@odata.type' = '#microsoft.graph.conditionalAccessEnumeratedExternalTenants'; membershipKind = 'enumerated'; members = @($Tenants) }
            } else {
                [pscustomobject]@{ '@odata.type' = '#microsoft.graph.conditionalAccessAllExternalTenants'; membershipKind = 'all' }
            }
            [pscustomobject]@{ guestOrExternalUserTypes = $Types -join ','; externalTenants = $externalTenants }
        }

        # Builds a filter the way Graph beta returns it.
        function Get-TestFilter {
            param(
                [string]$Mode = 'exclude',
                [string]$Rule = 'device.extensionAttribute1 -eq "SAW"'
            )
            [pscustomobject]@{ mode = $Mode; rule = $Rule }
        }
    }

    BeforeEach {
        $script:TestResult = $null
        Mock -ModuleName Maester Add-MtTestResultDetail { $script:TestResult = $Result }
        # Names resolve by ID; anything not listed fails to resolve.
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            switch ($UniqueId) {
                '11111111-1111-1111-1111-111111111111' { return [pscustomobject]@{ displayName = 'breakglass1' } }
                '22222222-2222-2222-2222-222222222222' { return [pscustomobject]@{ displayName = 'Contoso Agent' } }
                '33333333-3333-3333-3333-333333333333' { return [pscustomobject]@{ displayName = 'Contoso Agent User' } }
                default { throw 'Not found' }
            }
        }
    }

    It 'passes when nothing is excluded' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' }

        Test-MtCaGap | Should -BeTrue
        $script:TestResult | Should -Match 'All excluded objects seem to have a fallback'
    }

    It 'reports an excluded user with no fallback (existing behaviour)' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeUsers $script:BreakGlassUser }

        Test-MtCaGap | Should -BeFalse
        $script:TestResult | Should -Match '(?m)^    User: breakglass1$'
        $script:TestResult | Should -Match "Excluded in policy 'All users MFA'"
    }

    It 'reports an excluded agent identity with no fallback' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            Get-TestPolicy -Name 'Block risky agents' -IncludeUsers 'None' -IncludeAgentIdServicePrincipals 'All' -ExcludeAgentIdServicePrincipals $script:AgentIdentity
        }

        Test-MtCaGap | Should -BeFalse
        $script:TestResult | Should -Match 'The following agent identity objects did not have a fallback'
        $script:TestResult | Should -Match '(?m)^    Agent identity: Contoso Agent$'
        $script:TestResult | Should -Match "Excluded in policy 'Block risky agents'"
        # Agent identities are looked up as service principals.
        Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'servicePrincipals' -and $UniqueId -eq '22222222-2222-2222-2222-222222222222' }
    }

    It 'passes when an excluded agent identity is included by ID in another enabled policy' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            Get-TestPolicy -Name 'Block risky agents' -IncludeUsers 'None' -IncludeAgentIdServicePrincipals 'All' -ExcludeAgentIdServicePrincipals $script:AgentIdentity
            Get-TestPolicy -Name 'Contoso agent policy' -IncludeUsers 'None' -IncludeAgentIdServicePrincipals $script:AgentIdentity -ExcludeAgentIdServicePrincipals @()
        }

        Test-MtCaGap | Should -BeTrue
    }

    It 'reports an excluded agent user with no fallback' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            Get-TestPolicy -Name 'Block risky agent users' -IncludeUsers 'None' -IncludeAgentUsers 'All' -ExcludeAgentUsers $script:AgentUser
        }

        Test-MtCaGap | Should -BeFalse
        $script:TestResult | Should -Match 'The following agent user objects did not have a fallback'
        $script:TestResult | Should -Match '(?m)^    Agent user: Contoso Agent User$'
        $script:TestResult | Should -Match "Excluded in policy 'Block risky agent users'"
        # Agents' user accounts are looked up as users.
        Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'users' -and $UniqueId -eq '33333333-3333-3333-3333-333333333333' }
    }

    It 'passes when an excluded agent user is included by ID in another enabled policy' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            Get-TestPolicy -Name 'Block risky agent users' -IncludeUsers 'None' -IncludeAgentUsers 'All' -ExcludeAgentUsers $script:AgentUser
            Get-TestPolicy -Name 'Contoso agent user policy' -IncludeUsers 'None' -IncludeAgentUsers $script:AgentUser -ExcludeAgentUsers @()
        }

        Test-MtCaGap | Should -BeTrue
    }

    It 'does not count an include of All as a fallback for an excluded agent' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            Get-TestPolicy -Name 'Block risky agents' -IncludeUsers 'None' -IncludeAgentIdServicePrincipals 'All' -ExcludeAgentIdServicePrincipals $script:AgentIdentity
            Get-TestPolicy -Name 'All agents MFA' -IncludeUsers 'None' -IncludeAgentIdServicePrincipals 'All' -ExcludeAgentIdServicePrincipals @()
        }

        Test-MtCaGap | Should -BeFalse
        $script:TestResult | Should -Match '(?m)^    Agent identity: Contoso Agent$'
    }

    It 'does not count a service principal or agent user include as a fallback for an excluded agent identity' {
        # An agent identity is a service principal, but the check keeps the three ID lists apart.
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            Get-TestPolicy -Name 'Block risky agents' -IncludeUsers 'None' -IncludeAgentIdServicePrincipals 'All' -ExcludeAgentIdServicePrincipals $script:AgentIdentity
            $sp = Get-TestPolicy -Name 'Workload identity policy' -IncludeUsers 'None'
            $sp.conditions.clientApplications = [pscustomobject]@{ includeServicePrincipals = @($script:AgentIdentity); excludeServicePrincipals = @() }
            $sp
            Get-TestPolicy -Name 'Agent user policy' -IncludeUsers 'None' -IncludeAgentUsers $script:AgentIdentity -ExcludeAgentUsers @()
        }

        Test-MtCaGap | Should -BeFalse
        $script:TestResult | Should -Match '(?m)^    Agent identity: Contoso Agent$'
    }

    It 'ignores agent exclusions in policies that are not enabled' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            Get-TestPolicy -Name 'Report-only agents' -State 'enabledForReportingButNotEnforced' -IncludeUsers 'None' -IncludeAgentIdServicePrincipals 'All' -ExcludeAgentIdServicePrincipals $script:AgentIdentity
            Get-TestPolicy -Name 'Off agent users' -State 'disabled' -IncludeUsers 'None' -IncludeAgentUsers 'All' -ExcludeAgentUsers $script:AgentUser
        }

        Test-MtCaGap | Should -BeTrue
    }

    It 'shows the ID when an agent name cannot be resolved' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            Get-TestPolicy -Name 'Block risky agents' -IncludeUsers 'None' -IncludeAgentIdServicePrincipals 'All' -ExcludeAgentIdServicePrincipals '44444444-4444-4444-4444-444444444444'
        }

        Test-MtCaGap | Should -BeFalse
        $script:TestResult | Should -Match 'Agent identity: 44444444-4444-4444-4444-444444444444 \(Unable to resolve GUID\)'
    }

    Context 'Issue 3024' {
        It 'does not need a fallback for an exclusion from a block policy' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Block legacy platforms' -IncludeUsers 'All' -ExcludeUsers '55555555-5555-5555-5555-555555555555' -BuiltInControls 'block'
            }

            Test-MtCaGap | Should -BeTrue
        }

        It 'still needs a fallback for an exclusion from a grant policy' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Block legacy platforms' -IncludeUsers 'All' -ExcludeUsers '55555555-5555-5555-5555-555555555555' -BuiltInControls 'block'
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeUsers $script:BreakGlassUser -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match '(?m)^    User: breakglass1$'
            $script:TestResult | Should -Not -Match '55555555'
        }

        It 'skips the configured emergency access accounts and groups' {
            Mock -ModuleName Maester Get-MtEmergencyAccessAccount {
                [pscustomobject]@{ ObjectId = '11111111-1111-1111-1111-111111111111'; Type = 'user' }
                [pscustomobject]@{ ObjectId = '66666666-6666-6666-6666-666666666666'; Type = 'group' }
            }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeUsers $script:BreakGlassUser -ExcludeGroups '66666666-6666-6666-6666-666666666666' -BuiltInControls 'mfa'
            }

            Test-MtCaGap -EmergencyAccessAccounts @(@{ Id = $script:BreakGlassUser }, @{ Id = '66666666-6666-6666-6666-666666666666'; Type = 'group' }) | Should -BeTrue
            $script:TestResult | Should -Match 'emergency access'
        }

        It 'reports every gap when the emergency access setting cannot be resolved' {
            Mock -ModuleName Maester Get-MtEmergencyAccessAccount { throw 'Could not resolve configured emergency access object(s): user: gone@contoso.com (not found)' }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeUsers $script:BreakGlassUser -BuiltInControls 'mfa'
            }

            Test-MtCaGap -EmergencyAccessAccounts @(@{ UserPrincipalName = 'gone@contoso.com' }) | Should -BeFalse
            $script:TestResult | Should -Match '(?m)^    User: breakglass1$'
            $script:TestResult | Should -Match 'could not be resolved'
        }
    }

    Context 'Issue 3177' {
        BeforeAll {
            $script:DirectorySyncRole = 'd29b2b05-8046-44ba-8758-1e26182fcf32'
            $script:ReportsReaderRole = '4a5d8f65-41da-4de4-8968-e035b65339cf'
        }

        It 'does not need a fallback for the Directory Synchronization Accounts role' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeRoles $script:DirectorySyncRole -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeTrue
        }

        It 'still needs a fallback for another role excluded by the same policy' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeRoles $script:DirectorySyncRole, $script:ReportsReaderRole -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match "(?m)^    Role: $script:ReportsReaderRole"
            $script:TestResult | Should -Not -Match $script:DirectorySyncRole
        }

        It 'names only the policies that exclude the role' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeRoles $script:ReportsReaderRole -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Compliant device' -IncludeUsers 'All' -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match "Role: $script:ReportsReaderRole[^\n]*\n\s+> Excluded in policy 'All users MFA'"
            $script:TestResult | Should -Not -Match "Excluded in policy 'Compliant device'"
        }

        It 'shows the role name from its role definition' {
            # Conditional Access stores a role's template ID. The role definition is found by that ID even when the role
            # isn't activated in the tenant.
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'roleManagement/directory/roleDefinitions' -and $UniqueId -eq '4a5d8f65-41da-4de4-8968-e035b65339cf') {
                    return [pscustomobject]@{ displayName = 'Reports Reader' }
                }
                throw 'Not found'
            }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeRoles $script:ReportsReaderRole -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match '(?m)^    Role: Reports Reader$'
            Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'roleManagement/directory/roleDefinitions' -and $UniqueId -eq '4a5d8f65-41da-4de4-8968-e035b65339cf' }
        }
    }

    Context 'Guest and external user types' {
        BeforeAll {
            $script:TenantA = 'aaaaaaaa-0000-4000-8000-00000000000a'
            $script:TenantB = 'bbbbbbbb-0000-4000-8000-00000000000b'
        }

        It 'reports an excluded type that no other policy includes' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match 'The following guest or external user types did not have a fallback'
            $script:TestResult | Should -Match '(?m)^    Guest or external user type: b2bCollaborationGuest \(all external tenants\)$'
            $script:TestResult | Should -Match "Excluded in policy 'All users MFA'"
        }

        It 'passes when another enabled policy includes the same type for all external tenants' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Guests MFA' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest', 'b2bDirectConnectUser') -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeTrue
        }

        It 'does not count an include for listed tenants as a fallback for all external tenants' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Partner guests MFA' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest' -Tenants $script:TenantA) -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match 'Guest or external user type: b2bCollaborationGuest \(all external tenants\)'
        }

        It 'counts an include for all external tenants as a fallback for listed tenants' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest' -Tenants $script:TenantA) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Guests MFA' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeTrue
        }

        It 'reports only the listed tenants and types that no other policy includes' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest', 'b2bCollaborationMember' -Tenants $script:TenantA, $script:TenantB) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Partner guests MFA' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest', 'b2bCollaborationMember' -Tenants $script:TenantA) -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match "Guest or external user type: b2bCollaborationGuest \(tenant $script:TenantB\)"
            $script:TestResult | Should -Match "Guest or external user type: b2bCollaborationMember \(tenant $script:TenantB\)"
            $script:TestResult | Should -Not -Match "tenant $script:TenantA"
        }

        It 'reads a condition without external tenants as all external tenants' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests ([pscustomobject]@{ guestOrExternalUserTypes = 'internalGuest' }) -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match '(?m)^    Guest or external user type: internalGuest \(all external tenants\)$'
        }

        It 'does not count an include from the policy that also excludes the same type' {
            # A policy's exclusion overrides its own include.
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Guests MFA' -IncludeGuests (Get-TestGuestCondition -Types 'internalGuest', 'b2bCollaborationGuest', 'b2bCollaborationMember', 'b2bDirectConnectUser', 'otherExternalUser', 'serviceProvider') -ExcludeGuests (Get-TestGuestCondition -Types 'serviceProvider') -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match '(?m)^    Guest or external user type: serviceProvider \(all external tenants\)$'
        }

        It 'does not count an include for all external tenants from the policy that excludes one of them' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Guests MFA' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest' -Tenants $script:TenantA) -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match "Guest or external user type: b2bCollaborationGuest \(tenant $script:TenantA\)"
        }

        It 'does not count an include for one tenant from a policy that excludes all external tenants' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest' -Tenants $script:TenantA) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Partner guests MFA' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest' -Tenants $script:TenantA) -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match "Guest or external user type: b2bCollaborationGuest \(tenant $script:TenantA\)"
        }

        It 'does not count an include for all external tenants from a policy that excludes one of them as a fallback for all of them' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Block guests except partner' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest' -Tenants $script:TenantA) -BuiltInControls 'block'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match '(?m)^    Guest or external user type: b2bCollaborationGuest \(all external tenants\)$'
        }

        It 'reports both the all-tenants exclusion and the tenant a policy leaves out' {
            # The partner tenant is checked first for the all-tenants exclusion, then for its own exclusion.
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Guests MFA except partner' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest' -Tenants $script:TenantA) -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match '(?m)^    Guest or external user type: b2bCollaborationGuest \(all external tenants\)$'
            $script:TestResult | Should -Match "(?m)^    Guest or external user type: b2bCollaborationGuest \(tenant $script:TenantA\)$"
        }

        It 'counts policies that together cover all external tenants' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Guests MFA except partner' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest' -Tenants $script:TenantA) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Partner guests MFA' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest' -Tenants $script:TenantA) -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeTrue
        }

        It 'does not count an include from a policy that excludes GuestsOrExternalUsers' {
            # The older excludeUsers value excludes every guest type, so the policy's own guest include is overridden.
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Guests MFA' -IncludeUsers 'GuestsOrExternalUsers' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'B2B guests MFA' -IncludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -ExcludeUsers 'GuestsOrExternalUsers' -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            $script:TestResult | Should -Match '(?m)^    Guest or external user type: b2bCollaborationGuest \(all external tenants\)$'
        }

        It 'counts an include of GuestsOrExternalUsers as every type for all external tenants' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest', 'serviceProvider') -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Guests MFA' -IncludeUsers 'GuestsOrExternalUsers' -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeTrue
        }

        It 'does not need a fallback for a type excluded from a block policy or from a policy that is not enabled' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Block legacy platforms' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'b2bCollaborationGuest') -BuiltInControls 'block'
                Get-TestPolicy -Name 'Report-only MFA' -State 'enabledForReportingButNotEnforced' -IncludeUsers 'All' -ExcludeGuests (Get-TestGuestCondition -Types 'serviceProvider') -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeTrue
        }
    }

    It 'reports user and agent gaps together' {
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
            Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeUsers $script:BreakGlassUser
            Get-TestPolicy -Name 'Block risky agent users' -IncludeUsers 'None' -IncludeAgentUsers 'All' -ExcludeAgentUsers $script:AgentUser
        }

        Test-MtCaGap | Should -BeFalse
        $script:TestResult | Should -Match '(?m)^    User: breakglass1$'
        $script:TestResult | Should -Match '(?m)^    Agent user: Contoso Agent User$'
    }

    Context 'Filters' {
        BeforeEach {
            $script:SawRule = 'device.extensionAttribute1 -eq "SAW"'
        }

        It 'asks for a review when an excluding filter has no matching include and nothing else is missing a fallback' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match 'All excluded objects that can be compared seem to have a fallback'
            $script:TestResult | Should -Match 'copy it with its quotes into the `ExcludedFilterRules` parameter'
            $script:TestResult | Should -Match '(?m)^    Device filter: "device\.extensionAttribute1 -eq \\"SAW\\""$'
            $script:TestResult | Should -Match "(?m)^        > Excluded in policy 'All users MFA'$"
        }

        It 'reads the <Kind>' -ForEach @(
            @{ Kind = 'Device filter'; Parameter = 'DeviceFilter' }
            @{ Kind = 'Application filter'; Parameter = 'ApplicationFilter' }
            @{ Kind = 'Service principal filter'; Parameter = 'ServicePrincipalFilter' }
            @{ Kind = 'Agent identity filter'; Parameter = 'AgentIdentityFilter' }
            @{ Kind = 'Agent user filter'; Parameter = 'AgentUserFilter' }
        ) {
            $filterArgument = @{ $Parameter = (Get-TestFilter -Rule 'CustomSecurityAttribute.Contoso_Status -eq "Approved"') }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Filtered policy' -IncludeUsers 'All' -BuiltInControls 'mfa' @filterArgument
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match "(?m)^    $([regex]::Escape($Kind)): `"CustomSecurityAttribute\.Contoso_Status -eq \\`"Approved\\`"`"$"
        }

        It 'counts an include of the same rule in the same <Kind> as a fallback' -ForEach @(
            @{ Kind = 'Device filter'; Parameter = 'DeviceFilter' }
            @{ Kind = 'Application filter'; Parameter = 'ApplicationFilter' }
            @{ Kind = 'Service principal filter'; Parameter = 'ServicePrincipalFilter' }
            @{ Kind = 'Agent identity filter'; Parameter = 'AgentIdentityFilter' }
            @{ Kind = 'Agent user filter'; Parameter = 'AgentUserFilter' }
        ) {
            $excluding = @{ $Parameter = (Get-TestFilter -Rule 'CustomSecurityAttribute.Contoso_Status -eq "Approved"') }
            $including = @{ $Parameter = (Get-TestFilter -Mode 'include' -Rule 'CustomSecurityAttribute.Contoso_Status -eq "Approved"') }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Filtered policy' -IncludeUsers 'All' -BuiltInControls 'mfa' @excluding
                Get-TestPolicy -Name 'Fallback policy' -IncludeUsers 'All' -BuiltInControls 'mfa' @including
            }

            Test-MtCaGap | Should -BeTrue
            Should -Not -Invoke Add-MtTestResultDetail -ModuleName Maester -ParameterFilter { $Investigate }
            $script:TestResult | Should -Not -Match 'filter'
        }

        It 'passes when another enabled policy includes the same kind of filter with the same rule' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'SAW devices' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include') -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeTrue
            Should -Not -Invoke Add-MtTestResultDetail -ModuleName Maester -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match 'All excluded objects seem to have a fallback'
            $script:TestResult | Should -Not -Match 'filter'
        }

        It 'does not count an include of the same rule in another kind of filter' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ApplicationFilter (Get-TestFilter -Rule 'CustomSecurityAttribute.Contoso_Status -eq "Approved"') -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Approved agents' -IncludeUsers 'None' -AgentIdentityFilter (Get-TestFilter -Mode 'include' -Rule 'CustomSecurityAttribute.Contoso_Status -eq "Approved"') -BuiltInControls 'block'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match '(?m)^    Application filter: "CustomSecurityAttribute\.Contoso_Status -eq \\"Approved\\""$'
        }

        It 'does not count an include of a rule that is written differently' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'SAW devices' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include' -Rule 'device.extensionAttribute1 -eq "saw"') -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match '(?m)^    Device filter: "device\.extensionAttribute1 -eq \\"SAW\\""$'
        }

        It 'does not count an include of a rule that differs in spacing' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Rule 'device.displayName -eq "Kiosk  1"') -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Kiosk devices' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include' -Rule 'device.displayName -eq "Kiosk 1"') -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            # The rule is listed with the spacing inside it as written, so it does not read like the include it was
            # compared with.
            $script:TestResult | Should -Match '(?m)^    Device filter: "device\.displayName -eq \\"Kiosk  1\\""$'
        }

        It 'does not count an include of a rule that differs by a space at the end' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'SAW devices' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include' -Rule 'device.extensionAttribute1 -eq "SAW" ') -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
        }

        It 'does not count an include of a rule that differs by an invisible character' {
            # A zero-width space inside the value: -ceq calls the two rules equal, Microsoft Entra does not.
            $lookAlike = 'device.extensionAttribute1 -eq "SA' + [char]0x200B + 'W"'
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'SAW devices' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include' -Rule $lookAlike) -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
        }

        It 'lists two rules that only look the same as two entries' {
            $lookAlike = 'device.extensionAttribute1 -eq "SA' + [char]0x200B + 'W"'
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Admins compliant device' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Rule $lookAlike) -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            @([regex]::Matches($script:TestResult, 'Device filter: ')).Count | Should -Be 2
        }

        It 'asks for a review when the only other exclusion is a skipped emergency access account' {
            Mock -ModuleName Maester Get-MtEmergencyAccessAccount { [pscustomobject]@{ ObjectId = '11111111-1111-1111-1111-111111111111'; Type = 'user' } }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeUsers $script:BreakGlassUser -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
            }

            Test-MtCaGap -EmergencyAccessAccounts @(@{ Id = $script:BreakGlassUser }) | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match '(?m)^    Device filter: "device\.extensionAttribute1 -eq \\"SAW\\""$'
            $script:TestResult | Should -Match 'emergency access'
            $script:TestResult | Should -Not -Match 'breakglass1'
        }

        It 'lists a rule that holds line breaks on one line' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Rule "device.extensionAttribute1 -eq `"SAW`"`n -or device.extensionAttribute2 -eq `"PAW`"") -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            $script:TestResult | Should -Match '(?m)^    Device filter: "device\.extensionAttribute1 -eq \\"SAW\\"\\n -or device\.extensionAttribute2 -eq \\"PAW\\""$'
        }

        It 'needs no fallback for a filter that excludes from a block policy' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Block unless SAW' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'block'
            }

            Test-MtCaGap | Should -BeTrue
            Should -Not -Invoke Add-MtTestResultDetail -ModuleName Maester -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match 'All excluded objects seem to have a fallback'
        }

        It 'counts an include filter on a block policy as a fallback' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Block SAW devices' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include') -BuiltInControls 'block'
            }

            Test-MtCaGap | Should -BeTrue
            Should -Not -Invoke Add-MtTestResultDetail -ModuleName Maester -ParameterFilter { $Investigate }
        }

        It 'ignores the filters of policies that are not enabled' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Report-only include' -State 'enabledForReportingButNotEnforced' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include') -BuiltInControls 'compliantDevice'
                Get-TestPolicy -Name 'Off exclude' -State 'disabled' -IncludeUsers 'All' -ApplicationFilter (Get-TestFilter -Rule 'CustomSecurityAttribute.Contoso_Status -eq "Approved"') -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match '(?m)^    Device filter: '
            $script:TestResult | Should -Not -Match 'Application filter'
            $script:TestResult | Should -Not -Match 'Off exclude'
        }

        It 'stays failed and lists the filter when another object is missing a fallback' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeUsers $script:BreakGlassUser -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeFalse
            Should -Not -Invoke Add-MtTestResultDetail -ModuleName Maester -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match 'User: breakglass1'
            $script:TestResult | Should -Match '(?m)^    Device filter: "device\.extensionAttribute1 -eq \\"SAW\\""$'
            $script:TestResult | Should -Not -Match 'that can be compared'
        }

        It 'lists an include filter nowhere' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'SAW devices' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include') -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeTrue
            Should -Not -Invoke Add-MtTestResultDetail -ModuleName Maester -ParameterFilter { $Investigate }
            $script:TestResult | Should -Not -Match 'filter'
        }

        It 'asks for a review when a filter rule cannot be read' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ApplicationFilter ([pscustomobject]@{ mode = 'exclude'; rule = $null }) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Other policy' -IncludeUsers 'All' -ApplicationFilter ([pscustomobject]@{ mode = 'include'; rule = $null }) -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match '(?m)^    Application filter: \(the rule could not be read\)$'
        }

        It 'treats a rule that is only spaces as a rule that cannot be read' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Rule '   ') -BuiltInControls 'mfa'
                # An include with the same blank rule must not count as a fallback for it.
                Get-TestPolicy -Name 'Blank include' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include' -Rule '   ') -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match '(?m)^    Device filter: \(the rule could not be read\)$'
        }

        It 'asks for a review when a filter mode cannot be read' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter ([pscustomobject]@{ mode = $null; rule = 'device.extensionAttribute1 -eq "SAW"' }) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'SAW devices' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include') -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match '(?m)^    Device filter: "device\.extensionAttribute1 -eq \\"SAW\\"" \(the mode could not be read\)$'
            # The mode is unknown, so the policy is named without saying that it excludes.
            $script:TestResult | Should -Match "(?m)^        > In policy 'All users MFA'$"
            $script:TestResult | Should -Not -Match "Excluded in policy 'All users MFA'"
        }

        It 'lists the same rule twice when one filter excludes and the mode of the other cannot be read' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Unreadable mode' -IncludeUsers 'All' -DeviceFilter ([pscustomobject]@{ mode = $null; rule = 'device.extensionAttribute1 -eq "SAW"' }) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            @([regex]::Matches($script:TestResult, 'Device filter: ')).Count | Should -Be 2
            $script:TestResult | Should -Match "(?m)^        > In policy 'Unreadable mode'$"
            $script:TestResult | Should -Match "(?m)^        > Excluded in policy 'All users MFA'$"
        }

        It 'lists a rule once with every policy that excludes by it' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Admins compliant device' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap | Should -BeNullOrEmpty
            @([regex]::Matches($script:TestResult, 'Device filter: ')).Count | Should -Be 1
            $script:TestResult | Should -Match "(?m)^        > Excluded in policy 'All users MFA'$"
            $script:TestResult | Should -Match "(?m)^        > Excluded in policy 'Admins compliant device'$"
        }

        It 'skips a reviewed rule in the <Kind> and says so' -ForEach @(
            @{ Kind = 'Device filter'; Parameter = 'DeviceFilter' }
            @{ Kind = 'Application filter'; Parameter = 'ApplicationFilter' }
            @{ Kind = 'Service principal filter'; Parameter = 'ServicePrincipalFilter' }
            @{ Kind = 'Agent identity filter'; Parameter = 'AgentIdentityFilter' }
            @{ Kind = 'Agent user filter'; Parameter = 'AgentUserFilter' }
        ) {
            $filterArgument = @{ $Parameter = (Get-TestFilter -Rule 'CustomSecurityAttribute.Contoso_Status -eq "Approved"') }
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'Filtered policy' -IncludeUsers 'All' -BuiltInControls 'mfa' @filterArgument
            }

            Test-MtCaGap -ExcludedFilterRules 'CustomSecurityAttribute.Contoso_Status -eq "Approved"' | Should -BeTrue
            Should -Not -Invoke Add-MtTestResultDetail -ModuleName Maester -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match 'All excluded objects that can be compared seem to have a fallback'
            $script:TestResult | Should -Not -Match "(?m)^    $([regex]::Escape($Kind)): "
            $script:TestResult | Should -Match '(?m)^1 filter rule\(s\) are in the `ExcludedFilterRules` parameter, so they were skipped\.$'
        }

        It 'still asks for a review of a rule that is not in ExcludedFilterRules' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Phones MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Rule 'device.extensionAttribute2 -eq "TeamsPhoneDevice"') -BuiltInControls 'mfa'
            }

            Test-MtCaGap -ExcludedFilterRules $script:SawRule | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            @([regex]::Matches($script:TestResult, 'Device filter: ')).Count | Should -Be 1
            $script:TestResult | Should -Match '(?m)^    Device filter: "device\.extensionAttribute2 -eq \\"TeamsPhoneDevice\\""$'
            $script:TestResult | Should -Match '(?m)^1 filter rule\(s\) are in the `ExcludedFilterRules` parameter'
        }

        It 'lists a reviewed rule again when it differs by <Difference>' -ForEach @(
            @{ Difference = 'case'; Reviewed = 'device.extensionAttribute1 -eq "saw"' }
            @{ Difference = 'spacing'; Reviewed = 'device.extensionAttribute1  -eq "SAW"' }
            @{ Difference = 'a space at the end'; Reviewed = 'device.extensionAttribute1 -eq "SAW" ' }
            @{ Difference = 'an invisible character'; Reviewed = 'device.extensionAttribute1 -eq "SA' + [char]0x200B + 'W"' }
        ) {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
            }

            Test-MtCaGap -ExcludedFilterRules $Reviewed | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            $script:TestResult | Should -Match '(?m)^    Device filter: "device\.extensionAttribute1 -eq \\"SAW\\""$'
            $script:TestResult | Should -Not -Match 'were skipped'
        }

        It 'lists a rule with <Content> so that it can be copied into the config' -ForEach @(
            @{ Content = 'quotes'; Rule = 'device.extensionAttribute1 -eq "SAW"' }
            @{ Content = 'line breaks'; Rule = "device.extensionAttribute1 -eq `"SAW`"`r`n -or device.extensionAttribute2 -eq `"PAW`"" }
            @{ Content = 'a backslash'; Rule = 'device.displayName -startsWith "SAW\1"' }
            @{ Content = 'spaces around it'; Rule = ' device.extensionAttribute1 -eq "SAW" ' }
        ) {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Rule $Rule) -BuiltInControls 'mfa'
            }
            Test-MtCaGap | Should -BeNullOrEmpty
            $copied = [regex]::Match($script:TestResult, '(?m)^    Device filter: (.+)$').Groups[1].Value

            $config = "{ `"ExcludedFilterRules`": [ $copied ] }" | ConvertFrom-Json

            Test-MtCaGap -ExcludedFilterRules $config.ExcludedFilterRules | Should -BeTrue
            $script:TestResult | Should -Match '(?m)^1 filter rule\(s\) are in the `ExcludedFilterRules` parameter'
        }

        It 'counts a reviewed rule once when several policies use it, and leaves out a rule no policy uses' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Admins compliant device' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'compliantDevice'
                Get-TestPolicy -Name 'Phones MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Rule 'device.extensionAttribute2 -eq "TeamsPhoneDevice"') -BuiltInControls 'mfa'
            }

            $reviewed = $script:SawRule, 'device.extensionAttribute2 -eq "TeamsPhoneDevice"', 'device.extensionAttribute3 -eq "Kiosk"'
            Test-MtCaGap -ExcludedFilterRules $reviewed | Should -BeTrue
            $script:TestResult | Should -Match '(?m)^2 filter rule\(s\) are in the `ExcludedFilterRules` parameter'
        }

        It 'does not mention a reviewed rule that has a fallback' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'SAW devices' -IncludeUsers 'All' -DeviceFilter (Get-TestFilter -Mode 'include') -BuiltInControls 'compliantDevice'
            }

            Test-MtCaGap -ExcludedFilterRules $script:SawRule | Should -BeTrue
            $script:TestResult | Should -Match 'All excluded objects seem to have a fallback'
            $script:TestResult | Should -Not -Match 'filter'
        }

        It 'does not skip a rule that cannot be read when ExcludedFilterRules has a blank entry' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter ([pscustomobject]@{ mode = 'exclude'; rule = $null }) -BuiltInControls 'mfa'
                Get-TestPolicy -Name 'Blank rule' -IncludeUsers 'All' -ApplicationFilter (Get-TestFilter -Rule '   ') -BuiltInControls 'mfa'
            }

            Test-MtCaGap -ExcludedFilterRules '', '   ' | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
            @([regex]::Matches($script:TestResult, '\(the rule could not be read\)')).Count | Should -Be 2
            $script:TestResult | Should -Not -Match 'were skipped'
            # There is no rule to copy.
            $script:TestResult | Should -Match 'Review each one:'
            $script:TestResult | Should -Not -Match 'copy it with its quotes'
        }

        It 'skips a reviewed rule when the filter mode cannot be read' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -DeviceFilter ([pscustomobject]@{ mode = $null; rule = 'device.extensionAttribute1 -eq "SAW"' }) -BuiltInControls 'mfa'
            }

            Test-MtCaGap -ExcludedFilterRules $script:SawRule | Should -BeTrue
            $script:TestResult | Should -Match '(?m)^1 filter rule\(s\) are in the `ExcludedFilterRules` parameter'
        }

        It 'stays failed when a rule is skipped and another object is missing a fallback' {
            Mock -ModuleName Maester Get-MtConditionalAccessPolicy {
                Get-TestPolicy -Name 'All users MFA' -IncludeUsers 'All' -ExcludeUsers $script:BreakGlassUser -DeviceFilter (Get-TestFilter) -BuiltInControls 'mfa'
            }

            Test-MtCaGap -ExcludedFilterRules $script:SawRule | Should -BeFalse
            $script:TestResult | Should -Match 'User: breakglass1'
            $script:TestResult | Should -Not -Match 'that can be compared'
            $script:TestResult | Should -Not -Match 'Device filter: '
            $script:TestResult | Should -Match '(?m)^1 filter rule\(s\) are in the `ExcludedFilterRules` parameter'
        }
    }
}
