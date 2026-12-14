BeforeAll {
    Import-Module (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', 'Maester.psd1') -Force -WarningAction SilentlyContinue
}

Describe 'Test-MtCisaPermanentRoleAssignment' {
    It 'Passes and reports a permanent assignment to a configured emergency access user as excluded' {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            Mock Get-MtRole {
                @([pscustomobject]@{ id = 'role-1'; displayName = 'Global Administrator' })
            }
            Mock Get-MtEmergencyAccessAccount {
                @([pscustomobject]@{ ObjectId = 'break-glass-user'; DisplayName = 'Break Glass'; Type = 'user' })
            }
            Mock Invoke-MtGraphRequest {
                @([pscustomobject]@{
                        id          = 'assignment-1'
                        principalId = 'break-glass-user'
                        principal   = [pscustomobject]@{
                            id             = 'break-glass-user'
                            displayName    = 'Break Glass'
                            '@odata.type'  = '#microsoft.graph.user'
                        }
                        scheduleInfo = [pscustomobject]@{
                            expiration = [pscustomobject]@{ type = 'noExpiration' }
                        }
                    })
            }

            Test-MtCisaPermanentRoleAssignment -EmergencyAccessAccounts @(
                [pscustomobject]@{ Id = 'break-glass-user'; Type = 'user' }
            ) | Should -BeTrue

            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $Result -like 'Well done.*' -and $Result -like '*Break Glass*' -and $Result -like '*✅ Excluded*'
            }
        }
    }

    It 'Passes and reports a permanent assignment to a configured emergency access group as excluded' {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            Mock Get-MtRole {
                @([pscustomobject]@{ id = 'role-1'; displayName = 'Global Administrator' })
            }
            Mock Get-MtEmergencyAccessAccount {
                @([pscustomobject]@{ ObjectId = 'break-glass-group'; DisplayName = 'Break Glass Group'; Type = 'group' })
            }
            Mock Invoke-MtGraphRequest {
                @([pscustomobject]@{
                        id          = 'assignment-1'
                        principalId = 'break-glass-group'
                        principal   = [pscustomobject]@{
                            id            = 'break-glass-group'
                            displayName   = 'Break Glass Group'
                            '@odata.type' = '#microsoft.graph.group'
                        }
                        scheduleInfo = [pscustomobject]@{
                            expiration = [pscustomobject]@{ type = 'noExpiration' }
                        }
                    })
            }

            Test-MtCisaPermanentRoleAssignment -EmergencyAccessAccounts @(
                [pscustomobject]@{ Id = 'break-glass-group'; Type = 'group' }
            ) | Should -BeTrue

            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $Result -like '*Break Glass Group*' -and $Result -like '*✅ Excluded*'
            }
        }
    }

    It 'Fails when only some permanent assignments are excluded' {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            Mock Get-MtRole {
                @([pscustomobject]@{ id = 'role-1'; displayName = 'Global Administrator' })
            }
            Mock Get-MtEmergencyAccessAccount {
                @([pscustomobject]@{ ObjectId = 'break-glass-user'; DisplayName = 'Break Glass'; Type = 'user' })
            }
            Mock Invoke-MtGraphRequest {
                @(
                    [pscustomobject]@{
                        id          = 'assignment-1'
                        principalId = 'break-glass-user'
                        principal   = [pscustomobject]@{ displayName = 'Break Glass'; '@odata.type' = '#microsoft.graph.user' }
                        scheduleInfo = [pscustomobject]@{
                            expiration = [pscustomobject]@{ type = 'noExpiration' }
                        }
                    }
                    [pscustomobject]@{
                        id          = 'assignment-2'
                        principalId = 'ordinary-admin'
                        principal   = [pscustomobject]@{ displayName = 'Ordinary Admin'; '@odata.type' = '#microsoft.graph.user' }
                        scheduleInfo = [pscustomobject]@{
                            expiration = [pscustomobject]@{ type = 'noExpiration' }
                        }
                    }
                )
            }

            Test-MtCisaPermanentRoleAssignment -EmergencyAccessAccounts @(
                [pscustomobject]@{ Id = 'break-glass-user'; Type = 'user' }
            ) | Should -BeFalse

            Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter {
                $Result -like '*✅ Excluded*' -and $Result -like '*❌ No Expiration*' -and $Result -like '*Ordinary Admin*'
            }
        }
    }

    It 'Ignores time-bound active assignments' {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            Mock Get-MtRole {
                @([pscustomobject]@{ id = 'role-1'; displayName = 'Global Administrator' })
            }
            Mock Get-MtEmergencyAccessAccount { @() }
            Mock Invoke-MtGraphRequest {
                @([pscustomobject]@{
                        id          = 'assignment-1'
                        principalId = 'ordinary-admin'
                        principal   = [pscustomobject]@{ displayName = 'Ordinary Admin'; '@odata.type' = '#microsoft.graph.user' }
                        scheduleInfo = [pscustomobject]@{
                            expiration = [pscustomobject]@{ type = 'afterDateTime' }
                        }
                    })
            }

            Test-MtCisaPermanentRoleAssignment | Should -BeTrue
        }
    }

    It 'Treats a permanent assignment with no principal ID as indeterminate' {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            Mock Get-MtRole {
                @([pscustomobject]@{ id = 'role-1'; displayName = 'Global Administrator' })
            }
            Mock Get-MtEmergencyAccessAccount { @() }
            Mock Invoke-MtGraphRequest {
                @([pscustomobject]@{
                        id           = 'assignment-1'
                        principal    = [pscustomobject]@{ displayName = 'Unknown'; '@odata.type' = '#microsoft.graph.user' }
                        scheduleInfo = [pscustomobject]@{
                            expiration = [pscustomobject]@{ type = 'noExpiration' }
                        }
                    })
            }

            { Test-MtCisaPermanentRoleAssignment } | Should -Throw '*did not return a principal ID*'
        }
    }

    It 'Treats an assignment with no expiration type as indeterminate' {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            Mock Get-MtRole {
                @([pscustomobject]@{ id = 'role-1'; displayName = 'Global Administrator' })
            }
            Mock Get-MtEmergencyAccessAccount { @() }
            Mock Invoke-MtGraphRequest {
                @([pscustomobject]@{
                        id          = 'assignment-1'
                        principalId = 'ordinary-admin'
                        principal   = [pscustomobject]@{ displayName = 'Ordinary Admin'; '@odata.type' = '#microsoft.graph.user' }
                        scheduleInfo = [pscustomobject]@{}
                    })
            }

            { Test-MtCisaPermanentRoleAssignment } | Should -Throw '*did not return an expiration type*'
        }
    }

    It 'Passes when no active assignments are returned' {
        InModuleScope Maester {
            Mock Add-MtTestResultDetail {}
            Mock Get-MtRole {
                @([pscustomobject]@{ id = 'role-1'; displayName = 'Global Administrator' })
            }
            Mock Get-MtEmergencyAccessAccount { @() }
            Mock Invoke-MtGraphRequest { @() }

            Test-MtCisaPermanentRoleAssignment | Should -BeTrue
        }
    }

    It 'Forwards emergency access accounts through the DISA shim' {
        InModuleScope Maester {
            Mock Test-MtCisaPermanentRoleAssignment { $true }

            Test-MtDisaEntraNoPermanentPrivilegedAssignment -EmergencyAccessAccounts @(
                [pscustomobject]@{ Id = 'break-glass-user'; Type = 'user' }
            ) | Should -BeTrue

            Should -Invoke Test-MtCisaPermanentRoleAssignment -Times 1 -Exactly -ParameterFilter {
                $EmergencyAccessAccounts.Count -eq 1 -and $EmergencyAccessAccounts[0].Id -eq 'break-glass-user'
            }
        }
    }
}
