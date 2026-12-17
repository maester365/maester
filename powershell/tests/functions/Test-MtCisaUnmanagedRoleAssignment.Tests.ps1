BeforeAll {
    Import-Module (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', 'Maester.psd1') -Force -WarningAction SilentlyContinue
}

Describe 'Test-MtCisaUnmanagedRoleAssignment' {
    BeforeEach {
        Mock -ModuleName Maester Add-MtTestResultDetail {}
        Mock -ModuleName Maester Get-MtRole {
            @([pscustomobject]@{ id = 'role-1'; displayName = 'Global Administrator' })
        }
    }

    It 'Passes and reports an assignment made outside PIM to a configured emergency access user as excluded' {
        InModuleScope Maester {
            Mock Get-MtEmergencyAccessAccount {
                @([pscustomobject]@{ ObjectId = 'break-glass-user'; DisplayName = 'Break Glass'; Type = 'user' })
            }
            Mock Invoke-MtGraphRequest {
                @([pscustomobject]@{
                        id           = 'assignment-1'
                        principalId  = 'break-glass-user'
                        createdUsing = $null
                        principal    = [pscustomobject]@{ id = 'break-glass-user'; displayName = 'Break Glass'; '@odata.type' = '#microsoft.graph.user' }
                        scheduleInfo = [pscustomobject]@{ startDateTime = '2026-01-01T00:00:00Z' }
                    })
            }

            Test-MtCisaUnmanagedRoleAssignment -EmergencyAccessAccounts @(
                [pscustomobject]@{ Id = 'break-glass-user'; Type = 'user' }
            ) | Should -BeTrue

            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $Result -like 'Well done.*' -and $Result -like '*Break Glass*' -and $Result -like '*✅ Excluded*'
            }
        }
    }

    It 'Passes and reports an assignment made outside PIM to a configured emergency access group as excluded' {
        InModuleScope Maester {
            Mock Get-MtEmergencyAccessAccount {
                @([pscustomobject]@{ ObjectId = 'break-glass-group'; DisplayName = 'Break Glass Group'; Type = 'group' })
            }
            Mock Invoke-MtGraphRequest {
                @([pscustomobject]@{
                        id           = 'assignment-1'
                        principalId  = 'break-glass-group'
                        createdUsing = $null
                        principal    = [pscustomobject]@{ id = 'break-glass-group'; displayName = 'Break Glass Group'; '@odata.type' = '#microsoft.graph.group' }
                        scheduleInfo = [pscustomobject]@{ startDateTime = $null }
                    })
            }

            Test-MtCisaUnmanagedRoleAssignment -EmergencyAccessAccounts @(
                [pscustomobject]@{ Id = 'break-glass-group'; Type = 'group' }
            ) | Should -BeTrue

            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $Result -like '*Break Glass Group*' -and $Result -like '*✅ Excluded*'
            }
        }
    }

    It 'Fails when only some assignments made outside PIM are excluded' {
        InModuleScope Maester {
            Mock Get-MtEmergencyAccessAccount {
                @([pscustomobject]@{ ObjectId = 'break-glass-user'; DisplayName = 'Break Glass'; Type = 'user' })
            }
            Mock Invoke-MtGraphRequest {
                @(
                    [pscustomobject]@{
                        id           = 'assignment-1'
                        principalId  = 'break-glass-user'
                        createdUsing = $null
                        principal    = [pscustomobject]@{ id = 'break-glass-user'; displayName = 'Break Glass'; '@odata.type' = '#microsoft.graph.user' }
                        scheduleInfo = [pscustomobject]@{ startDateTime = '2026-01-01T00:00:00Z' }
                    }
                    [pscustomobject]@{
                        id           = 'assignment-2'
                        principalId  = 'ordinary-admin'
                        createdUsing = $null
                        principal    = [pscustomobject]@{ id = 'ordinary-admin'; displayName = 'Ordinary Admin'; '@odata.type' = '#microsoft.graph.user' }
                        scheduleInfo = [pscustomobject]@{ startDateTime = '2026-01-01T00:00:00Z' }
                    }
                )
            }

            Test-MtCisaUnmanagedRoleAssignment -EmergencyAccessAccounts @(
                [pscustomobject]@{ Id = 'break-glass-user'; Type = 'user' }
            ) | Should -BeFalse

            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $Result -like '*✅ Excluded*' -and $Result -like '*❌ No Start Date*' -and $Result -like '*Ordinary Admin*'
            }
        }
    }

    It 'Fails an assignment made outside PIM when no emergency access accounts are configured' {
        InModuleScope Maester {
            Mock Get-MtEmergencyAccessAccount { @() }
            Mock Invoke-MtGraphRequest {
                @([pscustomobject]@{
                        id           = 'assignment-1'
                        principalId  = 'break-glass-user'
                        createdUsing = $null
                        principal    = [pscustomobject]@{ id = 'break-glass-user'; displayName = 'Break Glass'; '@odata.type' = '#microsoft.graph.user' }
                        scheduleInfo = [pscustomobject]@{ startDateTime = '2026-01-01T00:00:00Z' }
                    })
            }

            Test-MtCisaUnmanagedRoleAssignment | Should -BeFalse

            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $Result -like '*❌ No Start Date*' -and $Result -notlike '*✅ Excluded*'
            }
        }
    }

    It 'Ignores assignments made through PIM' {
        InModuleScope Maester {
            Mock Get-MtEmergencyAccessAccount { @() }
            Mock Invoke-MtGraphRequest {
                @([pscustomobject]@{
                        id           = 'assignment-1'
                        principalId  = 'ordinary-admin'
                        createdUsing = 'request-1'
                        principal    = [pscustomobject]@{ id = 'ordinary-admin'; displayName = 'Ordinary Admin'; '@odata.type' = '#microsoft.graph.user' }
                        scheduleInfo = [pscustomobject]@{ startDateTime = '2026-01-01T00:00:00Z' }
                    })
            }

            Test-MtCisaUnmanagedRoleAssignment | Should -BeTrue
        }
    }

    It 'Passes when no active assignments are returned' {
        InModuleScope Maester {
            Mock Get-MtEmergencyAccessAccount { @() }
            Mock Invoke-MtGraphRequest { @() }

            Test-MtCisaUnmanagedRoleAssignment | Should -BeTrue
        }
    }
}
