Describe 'Entra ID Protection unremediated high-risk users (MT.1260)' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # The native-test function is not exported; reach it the same way the agent tests do.
        Use-MtModuleFunction -Name Test-MtEntraUnremediatedHighRiskUser
    }

    BeforeEach {
        Mock -ModuleName Maester Get-MtIndirectPrivilegedUser { [pscustomobject]@{ Users = @{}; Complete = $true; EligibleGroupsChecked = $true } }
        $script:TestResult = $null
        $script:SkippedBecause = $null
        $script:SkippedError = $null
        $script:Severity = $null
        $script:GraphObjects = $null
        $script:GraphObjectType = $null

        Mock -ModuleName Maester Test-MtConnection { return $true }
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result, $SkippedBecause, $SkippedError, $Severity, $GraphObjects, $GraphObjectType)

            $script:TestResult = $Result
            $script:SkippedBecause = $SkippedBecause
            $script:SkippedError = $SkippedError
            $script:Severity = $Severity
            $script:GraphObjects = $GraphObjects
            $script:GraphObjectType = $GraphObjectType
        }

        # Role lookups default to "no roles". Tests that need roles override these.
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() } -ParameterFilter {
            $RelativeUri -eq 'roleManagement/directory/roleDefinitions'
        }
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
            return [pscustomobject]@{ Assignments = @(); EligibleChecked = $true }
        }
    }

    AfterEach {
        # Result text must not contain backtick-wrapped code spans (repo result-text lint).
        if ($null -ne $script:TestResult) {
            $script:TestResult | Should -Not -Match '`[^`]+`'
        }
    }

    It 'passes when there are no high-risk users' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeTrue
        $script:TestResult | Should -Match 'Well done'
        # The high-risk filter is what separates this check from MT.1261.
        Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
            $ApiVersion -eq 'v1.0' -and
            $RelativeUri -eq 'identityProtection/riskyUsers' -and
            $Filter -eq "riskLevel eq 'high'"
        }
        # A clean tenant makes no role lookups.
        Should -Invoke Get-MtDirectoryRoleAssignment -ModuleName Maester -Exactly -Times 0
    }

    It 'fails when a high-risk user is atRisk' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id                      = 'user-1'
                    userPrincipalName       = 'alice@contoso.com'
                    userDisplayName         = 'Alice'
                    riskLevel               = 'high'
                    riskState               = 'atRisk'
                    riskDetail              = 'none'
                    riskLastUpdatedDateTime = '2026-10-01T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
        $script:TestResult | Should -Match 'alice\\?@contoso\.com'
        $script:TestResult | Should -Match 'atRisk'
    }

    It 'escapes a tenant-controlled display name so it cannot render as a link' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id                      = 'user-1'
                    userPrincipalName       = 'alice@contoso.com'
                    userDisplayName         = '[Sign in again](https://phish.example)'
                    riskLevel               = 'high'
                    riskState               = 'atRisk'
                    riskDetail              = 'none'
                    riskLastUpdatedDateTime = '2026-10-01T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
        $script:TestResult | Should -Not -Match '\| \[Sign in again\]\('
        $script:TestResult | Should -Match ([regex]::Escape('\[Sign in again\]\(https\://phish.example\)'))
    }

    It 'fails when a high-risk user is confirmedCompromised (must not be treated as remediated)' {
        # This is the case that breaks if the check filters on riskState eq atRisk only:
        # confirmCompromised lands a user in confirmedCompromised, which is still unremediated.
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id                      = 'user-2'
                    userPrincipalName       = 'bob@contoso.com'
                    userDisplayName         = 'Bob'
                    riskLevel               = 'high'
                    riskState               = 'confirmedCompromised'
                    riskDetail              = 'adminConfirmedUserCompromised'
                    riskLastUpdatedDateTime = '2026-10-02T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
        $script:TestResult | Should -Match 'bob\\?@contoso\.com'
        $script:TestResult | Should -Match 'confirmedCompromised'
    }

    It 'passes when the only high-risk users are already remediated or dismissed' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'user-3'; userPrincipalName = 'carol@contoso.com'; userDisplayName = 'Carol'
                    riskLevel = 'high'; riskState = 'remediated'; riskDetail = 'userPerformedSecuredPasswordReset'
                    riskLastUpdatedDateTime = '2026-10-03T00:00:00Z'
                },
                [pscustomobject]@{
                    id = 'user-4'; userPrincipalName = 'dave@contoso.com'; userDisplayName = 'Dave'
                    riskLevel = 'high'; riskState = 'dismissed'; riskDetail = 'adminDismissedAllRiskForUser'
                    riskLastUpdatedDateTime = '2026-10-04T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeTrue
        $script:TestResult | Should -Match 'Well done'
    }

    It 'reports only the unremediated users in a mixed set' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'user-1'; userPrincipalName = 'alice@contoso.com'; userDisplayName = 'Alice'
                    riskLevel = 'high'; riskState = 'atRisk'; riskDetail = 'none'
                    riskLastUpdatedDateTime = '2026-10-01T00:00:00Z'
                },
                [pscustomobject]@{
                    id = 'user-3'; userPrincipalName = 'carol@contoso.com'; userDisplayName = 'Carol'
                    riskLevel = 'high'; riskState = 'remediated'; riskDetail = 'userPerformedSecuredPasswordReset'
                    riskLastUpdatedDateTime = '2026-10-03T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
        $script:TestResult | Should -Match 'alice\\?@contoso\.com'
        $script:TestResult | Should -Not -Match 'carol\\?@contoso\.com'
        $script:TestResult | Should -Match 'Found 1 high-risk'
    }

    It 'does not report a deleted user, who cannot sign in and leaves nothing to act on' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'user-5'; isDeleted = $true; userPrincipalName = 'erin@contoso.com'; userDisplayName = 'Erin'
                    riskLevel = 'high'; riskState = 'atRisk'; riskDetail = 'none'
                    riskLastUpdatedDateTime = '2026-10-05T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeTrue
        $script:TestResult | Should -Match 'Well done'
    }

    It 'passes the unremediated users to the report as affected objects' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'user-1'; userPrincipalName = 'alice@contoso.com'; userDisplayName = 'Alice'
                    riskLevel = 'high'; riskState = 'atRisk'; riskDetail = 'none'
                    riskLastUpdatedDateTime = '2026-10-01T00:00:00Z'
                },
                [pscustomobject]@{
                    id = 'user-2'; userPrincipalName = 'bob@contoso.com'; userDisplayName = 'Bob'
                    riskLevel = 'high'; riskState = 'confirmedCompromised'; riskDetail = 'none'
                    riskLastUpdatedDateTime = '2026-10-02T00:00:00Z'
                }
            )
        } -ParameterFilter { $RelativeUri -eq 'identityProtection/riskyUsers' }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
        $script:GraphObjectType | Should -Be 'IdentityProtection'
        @($script:GraphObjects).Count | Should -Be 2
        @($script:GraphObjects.id) | Should -Be @('user-1', 'user-2')
        @($script:GraphObjects.displayName) | Should -Be @('Alice', 'Bob')
        @($script:GraphObjects.userPrincipalName) | Should -Be @('alice@contoso.com', 'bob@contoso.com')
    }

    It 'passes no affected objects when no user is left unremediated' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() } -ParameterFilter { $RelativeUri -eq 'identityProtection/riskyUsers' }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeTrue
        $script:GraphObjects | Should -BeNullOrEmpty
    }

    It 'skips as NotAuthorized on a 403 from Graph' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw '403 Forbidden: Authorization_RequestDenied' }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeNullOrEmpty
        $script:SkippedBecause | Should -Be 'NotAuthorized'
    }

    It 'lets an unexpected failure throw so the engine records it as Error' {
        # The engine owns the try: a non-403 failure must propagate, not be swallowed by the check.
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Service unavailable' }

        { Test-MtEntraUnremediatedHighRiskUser } | Should -Throw '*Service unavailable*'
    }

    It 'lets a failure that only mentions authorization throw, because it is not a 403' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Authorization service unavailable' }

        { Test-MtEntraUnremediatedHighRiskUser } | Should -Throw '*Authorization service unavailable*'
        $script:SkippedBecause | Should -BeNullOrEmpty
    }

    It 'shows Unknown for a risk date that does not parse' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'user-1'; userPrincipalName = 'alice@contoso.com'; userDisplayName = 'Alice'
                    riskLevel = 'high'; riskState = 'atRisk'; riskDetail = 'none'
                    riskLastUpdatedDateTime = 'not a date'
                }
            )
        } -ParameterFilter { $RelativeUri -eq 'identityProtection/riskyUsers' }

        Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
        $script:TestResult | Should -Match '\| atRisk \| none \| Unknown \| None \|'
    }

    Context 'Privileged users at risk' {
        BeforeEach {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @(
                    [pscustomobject]@{ id = 'role-ga'; displayName = 'Global Administrator' },
                    [pscustomobject]@{ id = 'role-dr'; displayName = 'Directory Readers' }
                )
            } -ParameterFilter { $RelativeUri -eq 'roleManagement/directory/roleDefinitions' }

            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @(
                    [pscustomobject]@{
                        id = 'user-1'; userPrincipalName = 'alice@contoso.com'; userDisplayName = 'Alice'
                        riskLevel = 'high'; riskState = 'atRisk'; riskDetail = 'none'
                        riskLastUpdatedDateTime = '2026-10-01T00:00:00Z'
                    },
                    [pscustomobject]@{
                        id = 'user-2'; userPrincipalName = 'bob@contoso.com'; userDisplayName = 'Bob'
                        riskLevel = 'high'; riskState = 'atRisk'; riskDetail = 'none'
                        riskLastUpdatedDateTime = '2026-10-02T00:00:00Z'
                    }
                )
            } -ParameterFilter { $RelativeUri -eq 'identityProtection/riskyUsers' }

            Mock -ModuleName Maester Get-MtRoleInfo {
                return [pscustomobject]@{ IsPrivileged = ($RoleName -eq 'GlobalAdministrator') }
            }
        }

        It 'lists the role first when an at-risk user holds a privileged role' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'user-2'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }

            Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
            $script:Severity | Should -BeNullOrEmpty
            $script:TestResult | Should -Match 'Global Administrator'
            $script:TestResult | Should -Match '1 of them are privileged users'
            # The privileged user is listed first.
            # Matched as a regex rather than IndexOf, so the position is found whether or not the
            # escaping helper put a backslash before the @.
            # Both users must be present first; a missing match returns Index 0 and would pass the order check.
            $script:TestResult | Should -Match 'bob\\?@contoso\.com'
            $script:TestResult | Should -Match 'alice\\?@contoso\.com'
            [regex]::Match($script:TestResult, 'bob\\?@contoso\.com').Index |
                Should -BeLessThan ([regex]::Match($script:TestResult, 'alice\\?@contoso\.com').Index)
        }

        It 'treats a PIM-eligible privileged role as privileged' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'user-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Eligible' })
                    EligibleChecked = $true
                }
            }

            Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
            $script:Severity | Should -BeNullOrEmpty
            $script:TestResult | Should -Match 'Global Administrator \\\(eligible\\\)'
        }

        It 'does not list a non-privileged role' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'user-1'; roleDefinitionId = 'role-dr'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }

            Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
            $script:Severity | Should -BeNullOrEmpty
            $script:TestResult | Should -Not -Match 'Directory Readers'
        }

        It 'notes when PIM-eligible assignments could not be read' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{ Assignments = @(); EligibleChecked = $false }
            }

            Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
            $script:TestResult | Should -Match 'PIM-eligible role assignments were not checked'
        }

        It 'keeps the direct role and adds a note when role-assignable groups cannot be read' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @(
                        [pscustomobject]@{ principalId = 'user-2'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' },
                        [pscustomobject]@{ principalId = 'group-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' }
                    )
                    EligibleChecked = $true
                }
            }
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw '403 Forbidden' } -ParameterFilter { $RelativeUri -eq 'groups' }

            Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
            $script:TestResult | Should -Match '1 of them are privileged users'
            $script:TestResult | Should -Match 'roles held through a group may be missing'
        }

        It 'still reports the users when role assignments cannot be read' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment { throw 'Forbidden' }

            Test-MtEntraUnremediatedHighRiskUser | Should -BeFalse
            $script:TestResult | Should -Match 'alice\\?@contoso\.com'
            $script:TestResult | Should -Match 'privileged users were not identified'
            $script:Severity | Should -BeNullOrEmpty
        }
    }
}
