Describe 'Entra Agent ID security checks (MT.1204 - MT.1213)' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtEntraAgentBlueprintAllAllowedInheritance, Test-MtEntraAgentBlueprintCredentialHygiene, Test-MtEntraAgentBlueprintOpenAccess, Test-MtEntraAgentBlueprintRedirectUriHygiene, Test-MtEntraAgentDirectoryRoles, Test-MtEntraAgentForeignPrivileged, Test-MtEntraAgentInactive, Test-MtEntraAgentOwner, Test-MtEntraAgentSponsor, Test-MtEntraAgentUserExcessiveAccess
    }

    BeforeEach {
        $script:TestResult = $null
        $script:SkippedBecause = $null
        $script:SkippedError = $null
        $script:Investigate = $null

        Mock -ModuleName Maester Test-MtConnection { return $true }
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result, $SkippedBecause, $SkippedError, [switch] $Investigate)

            $script:TestResult = $Result
            $script:SkippedBecause = $SkippedBecause
            $script:SkippedError = $SkippedError
            $script:Investigate = $Investigate.IsPresent
        }
    }

    AfterEach {
        if ($null -ne $script:TestResult) {
            $script:TestResult | Should -Not -Match '`[^`]+`'
        }
    }

    Context 'MT.1204: Test-MtEntraAgentOwner' {
        It 'passes when every object has an active owner' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                switch -Wildcard ($RelativeUri) {
                    '*agentIdentityBlueprintPrincipal' {
                        return @([pscustomobject]@{ id = 'principal-1'; displayName = 'Principal 1' })
                    }
                    'applications/*' {
                        if ($RelativeUri -like '*/owners') {
                            return @([pscustomobject]@{ id = 'user-1'; accountEnabled = $true })
                        }
                        return @([pscustomobject]@{ id = 'blueprint-1'; displayName = 'Blueprint 1'; appId = 'app-1' })
                    }
                    'servicePrincipals/*' {
                        if ($RelativeUri -like '*/owners') {
                            return @([pscustomobject]@{ id = 'user-1'; accountEnabled = $true })
                        }
                        return @([pscustomobject]@{ id = 'identity-1'; displayName = 'Identity 1' })
                    }
                    default { return @() }
                }
            }

            Test-MtEntraAgentOwner | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports an object when it has no owners' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                switch -Wildcard ($RelativeUri) {
                    '*agentIdentityBlueprintPrincipal' { return @() }
                    'applications/*' { return @() }
                    'servicePrincipals/*' {
                        if ($RelativeUri -like '*/owners') { return @() }
                        return @([pscustomobject]@{ id = 'identity-1'; displayName = 'Identity 1' })
                    }
                    default { return @() }
                }
            }

            Test-MtEntraAgentOwner | Should -BeFalse
            $script:TestResult | Should -Match 'identity-1'
            $script:TestResult | Should -Match 'No owners are assigned'
        }

        It 'reports an object when all assigned owners are disabled' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                switch -Wildcard ($RelativeUri) {
                    '*agentIdentityBlueprintPrincipal' { return @() }
                    'applications/*' { return @() }
                    'servicePrincipals/*' {
                        if ($RelativeUri -like '*/owners') {
                            return @([pscustomobject]@{ id = 'user-disabled'; accountEnabled = $false })
                        }
                        return @([pscustomobject]@{ id = 'identity-1'; displayName = 'Identity 1' })
                    }
                    default { return @() }
                }
            }

            Test-MtEntraAgentOwner | Should -BeFalse
            $script:TestResult | Should -Match 'disabled accounts'
        }

        It 'is skipped as not applicable when the tenant has no Agent ID object' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @() }

            Test-MtEntraAgentOwner | Should -BeNullOrEmpty
            $script:SkippedBecause | Should -Be 'NotApplicable'
            Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Times 0 -Exactly -ParameterFilter { $RelativeUri -like '*/owners' }
        }

        It 'is skipped by the engine when Graph is disconnected' {
            # The engine gates on the [MaesterTest] Service declaration; the check no longer guards itself.
            foreach ($id in @('MT.1204')) {
                (Get-MtTest -Id $id).Service | Should -Contain 'Graph'
            }

            Mock -ModuleName Maester Test-MtConnection { return $false }
            foreach ($row in @(Invoke-MtTest -Id @('MT.1204'))) {
                $row.Result | Should -Be 'Skipped'
                $row.ReasonCode | Should -Be 'ServiceNotConnected'
            }
        }
    }

    Context 'MT.1205: Test-MtEntraAgentSponsor' {
        It 'passes when every object has assigned sponsors' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                switch -Wildcard ($RelativeUri) {
                    '*/sponsors' {
                        return @([pscustomobject]@{ id = 'sponsor-1'; accountEnabled = $true })
                    }
                    '*agentIdentity' {
                        return @([pscustomobject]@{ id = 'identity-1'; displayName = 'Identity 1' })
                    }
                    '*agentIdentityBlueprintPrincipal' {
                        return @([pscustomobject]@{ id = 'principal-1'; displayName = 'Principal 1'; appId = 'app-1' })
                    }
                    'applications/*' {
                        return @([pscustomobject]@{ id = 'blueprint-1'; displayName = 'Blueprint 1'; appId = 'app-1' })
                    }
                    default { return @() }
                }
            }

            Test-MtEntraAgentSponsor | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports a blueprint principal without sponsors' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                switch -Wildcard ($RelativeUri) {
                    '*/sponsors' { return @() }
                    '*agentIdentityBlueprintPrincipal' {
                        return @([pscustomobject]@{ id = 'principal-1'; displayName = 'Principal 1'; appId = 'app-1' })
                    }
                    'applications/*' { return @() }
                    default { return @() }
                }
            }

            Test-MtEntraAgentSponsor | Should -BeFalse
            $script:TestResult | Should -Match 'principal-1'
            $script:TestResult | Should -Match 'No sponsors are assigned'
        }

        It 'reports an agent identity without sponsors when its blueprint has one' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                switch -Wildcard ($RelativeUri) {
                    '*agentIdentity/sponsors' { return @() }
                    '*/sponsors' {
                        return @([pscustomobject]@{ id = 'sponsor-1'; accountEnabled = $true })
                    }
                    '*agentIdentity' {
                        return @([pscustomobject]@{ id = 'identity-1'; displayName = 'Identity 1' })
                    }
                    '*agentIdentityBlueprintPrincipal' {
                        return @([pscustomobject]@{ id = 'principal-1'; displayName = 'Principal 1'; appId = 'app-1' })
                    }
                    'applications/*' {
                        return @([pscustomobject]@{ id = 'blueprint-1'; displayName = 'Blueprint 1'; appId = 'app-1' })
                    }
                    default { return @() }
                }
            }

            Test-MtEntraAgentSponsor | Should -BeFalse
            $script:TestResult | Should -Match 'Found 1 Agent ID object'
            $script:TestResult | Should -Match 'identity-1 \| Identity 1 \| Agent Identity \| No sponsors are assigned'
        }

        It 'reports an agent identity when all assigned sponsors are disabled' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                switch -Wildcard ($RelativeUri) {
                    '*agentIdentity/sponsors' {
                        return @([pscustomobject]@{ id = 'sponsor-disabled'; accountEnabled = $false })
                    }
                    '*agentIdentity' {
                        return @([pscustomobject]@{ id = 'identity-1'; displayName = 'Identity 1' })
                    }
                    default { return @() }
                }
            }

            Test-MtEntraAgentSponsor | Should -BeFalse
            $script:TestResult | Should -Match 'identity-1 \| Identity 1 \| Agent Identity \| All assigned sponsors are disabled accounts'
        }

        It 'asks for a check when Graph does not return the status of a user sponsor' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                switch -Wildcard ($RelativeUri) {
                    '*agentIdentity/sponsors' {
                        return @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'sponsor-unreadable' })
                    }
                    '*agentIdentity' {
                        return @([pscustomobject]@{ id = 'identity-1'; displayName = 'Identity 1' })
                    }
                    default { return @() }
                }
            }

            Test-MtEntraAgentSponsor | Should -BeNullOrEmpty
            $script:Investigate | Should -BeTrue
            $script:TestResult | Should -Match '^For 1 Agent ID object'
            $script:TestResult | Should -Match 'identity-1 \| Identity 1 \| Agent Identity \| The account status of its sponsor cannot be read'
        }

        It 'still fails when another object has no sponsor' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                switch -Wildcard ($RelativeUri) {
                    '*agentIdentity/sponsors' {
                        return @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'sponsor-unreadable' })
                    }
                    '*/sponsors' { return @() }
                    '*agentIdentity' {
                        return @([pscustomobject]@{ id = 'identity-1'; displayName = 'Identity 1' })
                    }
                    '*agentIdentityBlueprintPrincipal' {
                        return @([pscustomobject]@{ id = 'principal-1'; displayName = 'Principal 1' })
                    }
                    default { return @() }
                }
            }

            Test-MtEntraAgentSponsor | Should -BeFalse
            $script:Investigate | Should -BeFalse
            $script:TestResult | Should -Match '^Found 1 Agent ID object\(s\) without assigned, active sponsors\. For 1 Agent ID object'
        }

        It 'accepts <Name> next to a sponsor whose status it cannot read' -ForEach @(
            @{ Name = 'a group'; Sponsor = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.group'; id = 'group-1' } }
            @{ Name = 'an enabled user'; Sponsor = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'user-1'; accountEnabled = $true } }
        ) {
            $script:ValidSponsor = $Sponsor
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                switch -Wildcard ($RelativeUri) {
                    '*agentIdentity/sponsors' {
                        return @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'sponsor-unreadable' }, $script:ValidSponsor)
                    }
                    '*agentIdentity' {
                        return @([pscustomobject]@{ id = 'identity-1'; displayName = 'Identity 1' })
                    }
                    default { return @() }
                }
            }

            Test-MtEntraAgentSponsor | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'is skipped as not applicable when the tenant has no Agent ID object' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @() }

            Test-MtEntraAgentSponsor | Should -BeNullOrEmpty
            $script:SkippedBecause | Should -Be 'NotApplicable'
            Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Times 0 -Exactly -ParameterFilter { $RelativeUri -like '*/sponsors' }
        }
    }

    Context 'MT.1206: Test-MtEntraAgentInactive' {
        It 'passes when enabled agents have recent sign-in activity' {
            $RecentDate = (Get-Date).AddDays(-10).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ appId = 'app-1'; lastSignInDateTime = $RecentDate })
                }
                return @([pscustomobject]@{ id = 'id-1'; appId = 'app-1'; displayName = 'Agent 1'; accountEnabled = $true })
            }

            Test-MtEntraAgentInactive | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports an enabled agent with stale sign-in activity' {
            $StaleDate = (Get-Date).AddDays(-200).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ appId = 'app-1'; lastSignInDateTime = $StaleDate })
                }
                return @([pscustomobject]@{ id = 'id-1'; appId = 'app-1'; displayName = 'Agent 1'; accountEnabled = $true })
            }

            Test-MtEntraAgentInactive | Should -BeFalse
            $script:TestResult | Should -Match 'id-1'
            $script:TestResult | Should -Match 'Inactive for'
        }

        It 'reports sign-in activity just beyond the inactivity threshold' {
            $StaleDate = (Get-Date).AddDays(-180.4).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ appId = 'app-1'; lastSignInDateTime = $StaleDate })
                }
                return @([pscustomobject]@{
                        id = 'id-boundary'; appId = 'app-1'; displayName = 'Boundary Agent'
                        accountEnabled = $true
                    })
            }

            Test-MtEntraAgentInactive | Should -BeFalse
            $script:TestResult | Should -Match 'id-boundary'
        }

        It 'reports unknown inactivity when creation date and sign-in activity are unavailable' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @()
                }
                return @([pscustomobject]@{
                    id = 'id-unknown'; appId = 'app-unknown'; displayName = 'Unknown Agent'
                    accountEnabled = $true; createdDateTime = $null
                })
            }

            Test-MtEntraAgentInactive | Should -BeFalse
            $script:TestResult | Should -Match 'id-unknown'
            $script:TestResult | Should -Match '\| Unknown \|'
            $script:TestResult | Should -Match 'creation date could not be determined'
        }

        It 'reports a fully dormant fleet whose blueprint still holds a live credential' {
            $StaleDate = (Get-Date).AddDays(-200).ToString('o')
            $ValidEnd = (Get-Date).AddDays(180).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ appId = 'app-1'; lastSignInDateTime = $StaleDate })
                }
                if ($RelativeUri -like '*agentIdentityBlueprint*' -and $RelativeUri -notlike '*servicePrincipals*') {
                    return @([pscustomobject]@{
                        id = 'bp-1'; displayName = 'BP 1'; appId = 'bp-app-1'
                        passwordCredentials = @([pscustomobject]@{ keyId = 'key-1'; endDateTime = $ValidEnd })
                    })
                }
                return @([pscustomobject]@{
                    id = 'id-1'; appId = 'app-1'; displayName = 'Agent 1'; accountEnabled = $true
                    agentIdentityBlueprintId = 'bp-app-1'
                })
            }

            Test-MtEntraAgentInactive | Should -BeFalse
            $script:TestResult | Should -Match 'bp-1'
            $script:TestResult | Should -Match 'fully dormant fleet'
        }

        It 'does not report a dormant fleet when the blueprint has no live credential' {
            $StaleDate = (Get-Date).AddDays(-200).ToString('o')
            $ExpiredEnd = (Get-Date).AddDays(-10).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ appId = 'app-1'; lastSignInDateTime = $StaleDate })
                }
                if ($RelativeUri -like '*agentIdentityBlueprint*' -and $RelativeUri -notlike '*servicePrincipals*') {
                    return @([pscustomobject]@{
                        id = 'bp-1'; displayName = 'BP 1'; appId = 'bp-app-1'
                        passwordCredentials = @([pscustomobject]@{ keyId = 'key-1'; endDateTime = $ExpiredEnd })
                    })
                }
                return @([pscustomobject]@{
                    id = 'id-1'; appId = 'app-1'; displayName = 'Agent 1'; accountEnabled = $true
                    agentIdentityBlueprintId = 'bp-app-1'
                })
            }

            Test-MtEntraAgentInactive | Should -BeFalse
            $script:TestResult | Should -Match 'id-1'
            $script:TestResult | Should -Not -Match 'fully dormant fleet'
        }

        It 'filters sign-in activity by agent appId instead of reading the tenant-wide report' {
            $RecentDate = (Get-Date).AddDays(-10).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ appId = 'app-1'; lastSignInDateTime = $RecentDate })
                }
                return @([pscustomobject]@{ id = 'id-1'; appId = 'app-1'; displayName = 'Agent 1'; accountEnabled = $true })
            }

            Test-MtEntraAgentInactive | Should -BeTrue
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly 1 -ParameterFilter {
                $RelativeUri -eq 'reports/servicePrincipalSignInActivities' -and $Filter -eq "appId eq 'app-1'"
            }
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly 0 -ParameterFilter {
                $RelativeUri -like 'reports/*' -and [string]::IsNullOrEmpty($Filter)
            }
        }
    }

    Context 'MT.1207: Test-MtEntraAgentForeignPrivileged' {
        It 'passes when no foreign blueprints exist' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'organization') {
                    return @([pscustomobject]@{ id = 'local-tenant-123' })
                }
                if ($RelativeUri -like '*agentIdentityBlueprintPrincipal') {
                    return @([pscustomobject]@{
                        id = 'principal-1'; displayName = 'Principal 1'; appId = 'app-1'; appOwnerOrganizationId = 'local-tenant-123'
                    })
                }
                return @()
            }

            Test-MtEntraAgentForeignPrivileged | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'uses the Graph context tenant when organization does not return an ID' {
            Mock -ModuleName Maester Get-MgContext {
                return [pscustomobject]@{ TenantId = 'local-tenant-123' }
            }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'organization') { return @() }
                if ($RelativeUri -like '*agentIdentityBlueprintPrincipal') {
                    return @([pscustomobject]@{
                        id = 'principal-1'; displayName = 'Principal 1'; appId = 'app-1'
                        appOwnerOrganizationId = 'local-tenant-123'
                    })
                }
                return @()
            }

            Test-MtEntraAgentForeignPrivileged | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports a foreign blueprint principal with assigned directory role' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'organization') {
                    return @([pscustomobject]@{ id = 'local-tenant-123' })
                }
                if ($RelativeUri -like '*agentIdentityBlueprintPrincipal') {
                    return @([pscustomobject]@{
                        id = 'foreign-principal-1'; displayName = 'Foreign Principal'; appId = 'foreign-app-1'; appOwnerOrganizationId = 'foreign-tenant-999'
                    })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{ id = 'role-ga'; displayName = 'Global Administrator'; isPrivileged = $true })
                }
                if ($RelativeUri -like '*roleAssignments') {
                    return @([pscustomobject]@{ principalId = 'foreign-principal-1'; roleDefinitionId = 'role-ga' })
                }
                return @()
            }

            Test-MtEntraAgentForeignPrivileged | Should -BeFalse
            $script:TestResult | Should -Match 'foreign-principal-1'
            $script:TestResult | Should -Match 'Global Administrator'
        }

        It 'passes when a foreign blueprint principal has a non-privileged directory role' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'organization') {
                    return @([pscustomobject]@{ id = 'local-tenant-123' })
                }
                if ($RelativeUri -like '*agentIdentityBlueprintPrincipal') {
                    return @([pscustomobject]@{
                        id = 'foreign-principal-1'; displayName = 'Foreign Principal'; appId = 'foreign-app-1'; appOwnerOrganizationId = 'foreign-tenant-999'
                    })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{ id = 'role-reader'; displayName = 'Reports Reader'; isPrivileged = $false })
                }
                if ($RelativeUri -like '*roleAssignments') {
                    return @([pscustomobject]@{ principalId = 'foreign-principal-1'; roleDefinitionId = 'role-reader' })
                }
                return @()
            }

            Test-MtEntraAgentForeignPrivileged | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'passes but reports application permissions on a foreign blueprint principal as an observation' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'organization') {
                    return @([pscustomobject]@{ id = 'local-tenant-123' })
                }
                if ($RelativeUri -like '*agentIdentityBlueprintPrincipal') {
                    return @([pscustomobject]@{
                        id = 'foreign-principal-1'; displayName = 'Foreign Principal'; appId = 'foreign-app-1'; appOwnerOrganizationId = 'foreign-tenant-999'
                    })
                }
                if ($RelativeUri -like '*appRoleAssignments') {
                    return @([pscustomobject]@{ id = 'assignment-1'; resourceDisplayName = 'Microsoft Graph'; appRoleId = 'role-id-1' })
                }
                return @()
            }

            Test-MtEntraAgentForeignPrivileged | Should -BeTrue
            $script:TestResult | Should -Match 'foreign-principal-1'
            $script:TestResult | Should -Match 'observation'
        }

        It 'passes but reports an unclassified directory role as an observation' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -eq 'organization') {
                    return @([pscustomobject]@{ id = 'local-tenant-123' })
                }
                if ($RelativeUri -like '*agentIdentityBlueprintPrincipal') {
                    return @([pscustomobject]@{
                        id = 'foreign-principal-1'; displayName = "Foreign`nPrincipal"
                        appId = 'foreign-app-1'; appOwnerOrganizationId = 'foreign-tenant-999'
                    })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{
                            id = 'custom-role'; displayName = "Custom`r`nAgent Role"
                        })
                }
                if ($RelativeUri -like '*roleAssignments') {
                    return @([pscustomobject]@{
                            principalId = 'foreign-principal-1'; roleDefinitionId = 'custom-role'
                        })
                }
                return @()
            }

            Test-MtEntraAgentForeignPrivileged | Should -BeTrue
            $script:TestResult | Should -Match 'Custom Agent Role'
            $script:TestResult | Should -Match 'Foreign Principal'
            $script:TestResult | Should -Not -Match "Foreign`nPrincipal"
            $script:TestResult | Should -Not -Match "Custom`r`nAgent Role"
            $script:TestResult | Should -Match 'could not be classified'
        }
    }

    Context 'MT.1208: Test-MtEntraAgentBlueprintCredentialHygiene' {
        It 'passes when blueprints have healthy credentials and no FIC' {
            $ValidEnd = (Get-Date).AddDays(180).ToString('o')
            $ValidStart = (Get-Date).AddDays(-10).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like '*federatedIdentityCredentials') { return @() }
                return @([pscustomobject]@{
                    id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1'
                    passwordCredentials = @([pscustomobject]@{ keyId = 'key-1'; startDateTime = $ValidStart; endDateTime = $ValidEnd })
                })
            }

            Test-MtEntraAgentBlueprintCredentialHygiene | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports a blueprint with an expired client secret' {
            $ExpiredEnd = (Get-Date).AddDays(-10).ToString('o')
            $ValidStart = (Get-Date).AddDays(-365).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like '*federatedIdentityCredentials') { return @() }
                return @([pscustomobject]@{
                    id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1'
                    passwordCredentials = @([pscustomobject]@{ keyId = 'expired-key'; startDateTime = $ValidStart; endDateTime = $ExpiredEnd })
                })
            }

            Test-MtEntraAgentBlueprintCredentialHygiene | Should -BeFalse
            $script:TestResult | Should -Match 'Expired secret'
        }

        It 'reports a blueprint with excessive active secrets' {
            $ValidEnd = (Get-Date).AddDays(180).ToString('o')
            $ValidStart = (Get-Date).AddDays(-10).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like '*federatedIdentityCredentials') { return @() }
                return @([pscustomobject]@{
                    id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1'
                    passwordCredentials = @(
                        [pscustomobject]@{ keyId = 'key-1'; startDateTime = $ValidStart; endDateTime = $ValidEnd },
                        [pscustomobject]@{ keyId = 'key-2'; startDateTime = $ValidStart; endDateTime = $ValidEnd },
                        [pscustomobject]@{ keyId = 'key-3'; startDateTime = $ValidStart; endDateTime = $ValidEnd }
                    )
                })
            }

            Test-MtEntraAgentBlueprintCredentialHygiene | Should -BeFalse
            $script:TestResult | Should -Match 'Excessive active secrets'
        }

        It 'reports a blueprint with an active secret retained alongside a FIC' {
            $ValidEnd = (Get-Date).AddDays(180).ToString('o')
            $ValidStart = (Get-Date).AddDays(-10).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like '*federatedIdentityCredentials') {
                    return @([pscustomobject]@{ id = 'fic-1' })
                }
                return @([pscustomobject]@{
                    id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1'
                    passwordCredentials = @([pscustomobject]@{ keyId = 'key-1'; startDateTime = $ValidStart; endDateTime = $ValidEnd })
                })
            }

            Test-MtEntraAgentBlueprintCredentialHygiene | Should -BeFalse
            $script:TestResult | Should -Match 'Secret \+ FIC'
        }

        It 'does not count a future client secret as active' {
            $FutureStart = (Get-Date).AddDays(10).ToString('o')
            $FutureEnd = (Get-Date).AddDays(190).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like '*federatedIdentityCredentials') {
                    return @([pscustomobject]@{ id = 'fic-1' })
                }
                return @([pscustomobject]@{
                    id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1'
                    passwordCredentials = @([pscustomobject]@{
                            keyId = 'future-key'; startDateTime = $FutureStart
                            endDateTime = $FutureEnd
                        })
                })
            }

            Test-MtEntraAgentBlueprintCredentialHygiene | Should -BeTrue
            $script:TestResult | Should -Not -Match 'Secret \+ FIC'
        }

        It 'reports a secret whose validity exceeds the limit by part of a day' {
            $ValidStart = (Get-Date).AddDays(-1).ToString('o')
            $ExcessiveEnd = (Get-Date).AddDays(729.4).ToString('o')
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like '*federatedIdentityCredentials') { return @() }
                return @([pscustomobject]@{
                    id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1'
                    passwordCredentials = @([pscustomobject]@{
                            keyId = 'long-key'; startDateTime = $ValidStart
                            endDateTime = $ExcessiveEnd
                        })
                })
            }

            Test-MtEntraAgentBlueprintCredentialHygiene | Should -BeFalse
            $script:TestResult | Should -Match 'Excessive validity lifespan'
        }
    }

    Context 'MT.1209: Test-MtEntraAgentDirectoryRoles' {
        It 'passes when no Agent ID has directory roles' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like '*roleAssignments') { return @() }
                if ($RelativeUri -like '*agentIdentity') {
                    return @([pscustomobject]@{ id = 'agent-1'; displayName = 'Agent 1'; appId = 'app-1' })
                }
                return @()
            }

            Test-MtEntraAgentDirectoryRoles | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports an Agent Identity with assigned directory role' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'servicePrincipals/microsoft.graph.agentIdentity') {
                    return @([pscustomobject]@{ id = 'agent-1'; displayName = 'Agent 1'; appId = 'app-1' })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{ id = 'role-appadmin'; displayName = 'Application Administrator'; isPrivileged = $true })
                }
                if ($RelativeUri -like '*roleAssignments') {
                    return @([pscustomobject]@{ principalId = 'agent-1'; roleDefinitionId = 'role-appadmin'; directoryScopeId = '/' })
                }
                return @()
            }

            Test-MtEntraAgentDirectoryRoles | Should -BeFalse
            $script:TestResult | Should -Match 'agent-1'
            $script:TestResult | Should -Match 'Application Administrator'
        }

        It 'passes when the only assigned role is not privileged' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'servicePrincipals/microsoft.graph.agentIdentity') {
                    return @([pscustomobject]@{ id = 'agent-1'; displayName = 'Agent 1'; appId = 'app-1' })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{ id = 'role-reader'; displayName = 'Reports Reader'; isPrivileged = $false })
                }
                if ($RelativeUri -like '*roleAssignments') {
                    return @([pscustomobject]@{ principalId = 'agent-1'; roleDefinitionId = 'role-reader'; directoryScopeId = '/' })
                }
                return @()
            }

            Test-MtEntraAgentDirectoryRoles | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports only the privileged role when an agent has both privileged and non-privileged roles' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'servicePrincipals/microsoft.graph.agentIdentity') {
                    return @([pscustomobject]@{ id = 'agent-1'; displayName = 'Agent 1'; appId = 'app-1' })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @(
                        [pscustomobject]@{ id = 'role-appadmin'; displayName = 'Application Administrator'; isPrivileged = $true }
                        [pscustomobject]@{ id = 'role-reader'; displayName = 'Reports Reader'; isPrivileged = $false }
                    )
                }
                if ($RelativeUri -like '*roleAssignments') {
                    return @(
                        [pscustomobject]@{ principalId = 'agent-1'; roleDefinitionId = 'role-appadmin'; directoryScopeId = '/' }
                        [pscustomobject]@{ principalId = 'agent-1'; roleDefinitionId = 'role-reader'; directoryScopeId = '/' }
                    )
                }
                return @()
            }

            Test-MtEntraAgentDirectoryRoles | Should -BeFalse
            $script:TestResult | Should -Match 'Application Administrator'
            $script:TestResult | Should -Not -Match 'Reports Reader'
        }

        It 'passes but reports an unresolved directory role as an observation' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'servicePrincipals/microsoft.graph.agentIdentity') {
                    return @([pscustomobject]@{
                            id = 'agent-1'; displayName = "Agent`n1"; appId = 'app-1'
                        })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{
                            id = 'custom-role'; displayName = "Custom`r`nAgent Role"
                        })
                }
                if ($RelativeUri -like '*roleAssignments') {
                    return @([pscustomobject]@{
                            principalId = 'agent-1'; roleDefinitionId = 'custom-role'
                            directoryScopeId = '/'
                        })
                }
                return @()
            }

            Test-MtEntraAgentDirectoryRoles | Should -BeTrue
            $script:TestResult | Should -Match 'Agent 1'
            $script:TestResult | Should -Match 'Custom Agent Role'
            $script:TestResult | Should -Not -Match "Agent`n1"
            $script:TestResult | Should -Not -Match "Custom`r`nAgent Role"
            $script:TestResult | Should -Match 'could not be classified'
        }
    }

    Context 'MT.1210: Test-MtEntraAgentUserExcessiveAccess' {
        It 'passes when agent users have no directory roles or role-assignable groups' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'users/microsoft.graph.agentUser') {
                    return @([pscustomobject]@{ id = 'agent-user-1'; displayName = 'Agent User 1'; userPrincipalName = 'au1@contoso.com' })
                }
                if ($RelativeUri -like '*/transitiveMemberOf/*') {
                    return @([pscustomobject]@{ id = 'grp-1'; displayName = 'Standard Group'; isAssignableToRole = $false })
                }
                return @()
            }

            Test-MtEntraAgentUserExcessiveAccess | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports an Agent User in a role-assignable group' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'users/microsoft.graph.agentUser') {
                    return @([pscustomobject]@{ id = 'agent-user-1'; displayName = 'Agent User 1'; userPrincipalName = 'au1@contoso.com' })
                }
                if ($RelativeUri -like '*/transitiveMemberOf/*') {
                    return @([pscustomobject]@{ id = 'grp-admin'; displayName = 'Tier 0 Admins'; isAssignableToRole = $true })
                }
                return @()
            }

            Test-MtEntraAgentUserExcessiveAccess | Should -BeFalse
            $script:TestResult | Should -Match 'agent-user-1'
            $script:TestResult | Should -Match 'Role-Assignable Group'
        }

        It 'passes when the only assigned role is not privileged' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'users/microsoft.graph.agentUser') {
                    return @([pscustomobject]@{ id = 'agent-user-1'; displayName = 'Agent User 1'; userPrincipalName = 'au1@contoso.com' })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{ id = 'role-reader'; displayName = 'Reports Reader'; isPrivileged = $false })
                }
                if ($RelativeUri -like '*roleAssignments') {
                    return @([pscustomobject]@{ principalId = 'agent-user-1'; roleDefinitionId = 'role-reader' })
                }
                if ($RelativeUri -like '*/transitiveMemberOf/*') {
                    return @([pscustomobject]@{ id = 'grp-1'; displayName = 'Standard Group'; isAssignableToRole = $false })
                }
                return @()
            }

            Test-MtEntraAgentUserExcessiveAccess | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'passes but reports an unclassified directory role as an observation' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'users/microsoft.graph.agentUser') {
                    return @([pscustomobject]@{
                        id = 'agent-user-1'; displayName = "Agent`nUser 1"
                        userPrincipalName = "au1@`r`ncontoso.com"
                    })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{
                            id = 'custom-role'; displayName = "Custom`r`nAgent Role"
                        })
                }
                if ($RelativeUri -like '*roleAssignments') {
                    return @([pscustomobject]@{
                            principalId = 'agent-user-1'; roleDefinitionId = 'custom-role'
                        })
                }
                if ($RelativeUri -like '*/transitiveMemberOf/*') { return @() }
                return @()
            }

            Test-MtEntraAgentUserExcessiveAccess | Should -BeTrue
            $script:TestResult | Should -Match 'Custom Agent Role'
            $script:TestResult | Should -Match 'Agent User 1'
            $script:TestResult | Should -Match 'au1\\@ contoso.com'
            $script:TestResult | Should -Not -Match "Agent`nUser 1"
            $script:TestResult | Should -Not -Match "au1@`r`ncontoso.com"
            $script:TestResult | Should -Not -Match "Custom`r`nAgent Role"
            $script:TestResult | Should -Match 'could not be classified'
        }

        It 'reports an Agent User that is PIM-eligible for a privileged role' {
            Mock -ModuleName Maester Get-MtLicenseInformation { 'P2' }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'users/microsoft.graph.agentUser') {
                    return @([pscustomobject]@{ id = 'agent-user-1'; displayName = 'Agent User 1'; userPrincipalName = 'au1@contoso.com' })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{ id = 'role-global-reader'; displayName = 'Global Reader' })
                }
                if ($RelativeUri -like '*roleEligibilityScheduleInstances') {
                    return @([pscustomobject]@{ principalId = 'agent-user-1'; roleDefinitionId = 'role-global-reader' })
                }
                return @()
            }

            Test-MtEntraAgentUserExcessiveAccess | Should -BeFalse
            $script:TestResult | Should -Match 'agent-user-1'
            $script:TestResult | Should -Match 'Eligible Directory Role'
            $script:TestResult | Should -Match 'Global Reader'
            $script:TestResult | Should -Not -Match 'were not checked'
        }

        It 'passes when the only eligible role is not privileged' {
            Mock -ModuleName Maester Get-MtLicenseInformation { 'P2' }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'users/microsoft.graph.agentUser') {
                    return @([pscustomobject]@{ id = 'agent-user-1'; displayName = 'Agent User 1'; userPrincipalName = 'au1@contoso.com' })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{ id = 'role-reader'; displayName = 'Reports Reader' })
                }
                if ($RelativeUri -like '*roleEligibilityScheduleInstances') {
                    return @([pscustomobject]@{ principalId = 'agent-user-1'; roleDefinitionId = 'role-reader' })
                }
                return @()
            }

            Test-MtEntraAgentUserExcessiveAccess | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'checks only active roles and says so when the tenant has no Entra ID P2 or Governance' {
            Mock -ModuleName Maester Get-MtLicenseInformation { 'P1' }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'users/microsoft.graph.agentUser') {
                    return @([pscustomobject]@{ id = 'agent-user-1'; displayName = 'Agent User 1'; userPrincipalName = 'au1@contoso.com' })
                }
                if ($RelativeUri -like '*roleDefinitions') {
                    return @([pscustomobject]@{ id = 'role-global-reader'; displayName = 'Global Reader' })
                }
                if ($RelativeUri -like '*roleAssignments') {
                    return @([pscustomobject]@{ principalId = 'agent-user-1'; roleDefinitionId = 'role-global-reader' })
                }
                return @()
            }

            Test-MtEntraAgentUserExcessiveAccess | Should -BeFalse
            $script:TestResult | Should -Match 'Directly assigned'
            $script:TestResult | Should -Not -Match 'Eligible Directory Role'
            $script:TestResult | Should -Match 'were not checked'
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly 0 -ParameterFilter { $RelativeUri -like '*ScheduleInstances' }
            # Same request as MT.1209, so it is served from the Graph cache when MT.1209 has run.
            Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly 1 -ParameterFilter {
                $RelativeUri -eq 'roleManagement/directory/roleAssignments' -and -not $DisableCache -and
                ($Select -join ',') -eq 'id,principalId,roleDefinitionId,directoryScopeId'
            }
        }
    }

    Context 'MT.1211: Test-MtEntraAgentBlueprintAllAllowedInheritance' {
        It 'passes when no blueprint uses allAllowed inheritance' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like '*inheritablePermissions') {
                    return @([pscustomobject]@{
                        resourceAppId     = '00000003-0000-0000-c000-000000000000'
                        inheritableScopes = [pscustomobject]@{ kind = 'enumerated' }
                        inheritableRoles  = [pscustomobject]@{ kind = 'none' }
                    })
                }
                return @([pscustomobject]@{ id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1' })
            }

            Test-MtEntraAgentBlueprintAllAllowedInheritance | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports a blueprint with allAllowed inheritable scopes' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like '*inheritablePermissions') {
                    return @([pscustomobject]@{
                        resourceAppId     = '00000003-0000-0000-c000-000000000000'
                        inheritableScopes = [pscustomobject]@{ kind = 'allAllowed' }
                        inheritableRoles  = [pscustomobject]@{ kind = 'none' }
                    })
                }
                return @([pscustomobject]@{ id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1' })
            }

            Test-MtEntraAgentBlueprintAllAllowedInheritance | Should -BeFalse
            $script:TestResult | Should -Match 'bp-1'
            $script:TestResult | Should -Match 'Delegated scopes'
        }
    }

    Context 'MT.1212: Test-MtEntraAgentBlueprintOpenAccess' {
        It 'passes when app roles require assignment' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{
                    id = 'principal-1'; displayName = 'Principal 1'; appId = 'app-1'
                    appRoleAssignmentRequired = $true
                    appRoles = @([pscustomobject]@{ id = 'role-1'; isEnabled = $true })
                })
            }

            Test-MtEntraAgentBlueprintOpenAccess | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports a blueprint principal exposing app roles without requiring assignment' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{
                    id = 'principal-1'; displayName = 'Principal 1'; appId = 'app-1'
                    appRoleAssignmentRequired = $false
                    appRoles = @([pscustomobject]@{ id = 'role-1'; isEnabled = $true })
                })
            }

            Test-MtEntraAgentBlueprintOpenAccess | Should -BeFalse
            $script:TestResult | Should -Match 'principal-1'
        }

        It 'passes when assignment is not required but no app roles are declared' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{
                    id = 'principal-1'; displayName = 'Principal 1'; appId = 'app-1'
                    appRoleAssignmentRequired = $false
                    appRoles = @()
                })
            }

            Test-MtEntraAgentBlueprintOpenAccess | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'passes when assignment is not required and appRoles is null' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{
                    id = 'principal-1'; displayName = 'Principal 1'; appId = 'app-1'
                    appRoleAssignmentRequired = $false
                    appRoles = $null
                })
            }

            Test-MtEntraAgentBlueprintOpenAccess | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'passes when assignment is not required and every app role is disabled' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{
                    id = 'principal-1'; displayName = 'Principal 1'; appId = 'app-1'
                    appRoleAssignmentRequired = $false
                    appRoles = @([pscustomobject]@{ id = 'role-1'; isEnabled = $false })
                })
            }

            Test-MtEntraAgentBlueprintOpenAccess | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }
    }

    Context 'MT.1213: Test-MtEntraAgentBlueprintRedirectUriHygiene' {
        It 'passes when redirect URIs are https and specific' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{
                    id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1'
                    web = [pscustomobject]@{ redirectUris = @('https://contoso.com/callback') }
                })
            }

            Test-MtEntraAgentBlueprintRedirectUriHygiene | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }

        It 'reports a blueprint with a wildcard redirect URI at High severity' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{
                    id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1'
                    web = [pscustomobject]@{ redirectUris = @('https://*.contoso.com/callback') }
                })
            }

            Test-MtEntraAgentBlueprintRedirectUriHygiene | Should -BeFalse
            $script:TestResult | Should -Match 'Wildcard redirect URI'
        }

        It 'reports a blueprint with a plain-http, non-loopback redirect URI' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{
                    id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1'
                    web = [pscustomobject]@{ redirectUris = @('http://contoso.com/callback') }
                })
            }

            Test-MtEntraAgentBlueprintRedirectUriHygiene | Should -BeFalse
            $script:TestResult | Should -Match 'Plain-http'
        }

        It 'passes for a plain-http loopback redirect URI' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{
                    id = 'bp-1'; displayName = 'BP 1'; appId = 'app-1'
                    web = [pscustomobject]@{ redirectUris = @('http://localhost:8080/callback') }
                })
            }

            Test-MtEntraAgentBlueprintRedirectUriHygiene | Should -BeTrue
            $script:TestResult | Should -Match 'Well done'
        }
    }
}
