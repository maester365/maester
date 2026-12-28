Describe 'Entra ID Protection unremediated medium-risk service principals (MT.1263)' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # The native-test function is not exported; reach it the same way the agent tests do.
        Use-MtModuleFunction -Name Test-MtEntraUnremediatedMediumRiskServicePrincipal
    }

    BeforeEach {
        $script:TestResult = $null
        $script:SkippedBecause = $null
        $script:SkippedError = $null
        $script:Severity = $null
        $script:GraphObjects = $null
        $script:GraphObjectType = $null

        Mock -ModuleName Maester Test-MtConnection { return $true }
        Mock -ModuleName Maester Get-MtLinkServicePrincipal { return "[$($ServicePrincipal.DisplayName)](link)" }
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

    It 'passes when there are no medium-risk service principals' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeTrue
        $script:TestResult | Should -Match 'Well done'
        # The medium-risk filter is what separates this check from MT.1262.
        Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
            $ApiVersion -eq 'v1.0' -and
            $RelativeUri -eq 'identityProtection/riskyServicePrincipals' -and
            $Filter -eq "riskLevel eq 'medium'"
        }
        # A clean tenant makes no role lookups.
        Should -Invoke Get-MtDirectoryRoleAssignment -ModuleName Maester -Exactly -Times 0
    }

    It 'fails when a medium-risk service principal is atRisk' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'sp-1'; appId = 'app-1'; displayName = 'Contoso Sync'; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'atRisk'; riskDetail = 'none'
                    riskLastUpdatedDateTime = '2026-10-01T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
        $script:TestResult | Should -Match 'Contoso Sync'
        $script:TestResult | Should -Match 'app-1'
        $script:TestResult | Should -Match 'atRisk'
    }

    It 'fails when a medium-risk service principal is confirmedCompromised (must not be treated as remediated)' {
        # confirmCompromised lands a service principal in confirmedCompromised, which is still unremediated.
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'sp-2'; appId = 'app-2'; displayName = 'Fabrikam Backup'; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'confirmedCompromised'; riskDetail = 'adminConfirmedServicePrincipalCompromised'
                    riskLastUpdatedDateTime = '2026-10-02T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
        $script:TestResult | Should -Match 'Fabrikam Backup'
        $script:TestResult | Should -Match 'confirmedCompromised'
    }

    It 'still reports a disabled medium-risk service principal (disabling does not close the risk)' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'sp-9'; appId = 'app-9'; displayName = 'Disabled App'; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'atRisk'; riskDetail = 'none'; isEnabled = $false
                    riskLastUpdatedDateTime = '2026-10-01T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
        $script:TestResult | Should -Match 'Disabled App'
        @($script:GraphObjects.id) | Should -Be @('sp-9')
    }

    It 'passes when the only medium-risk service principals are already remediated or dismissed' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'sp-3'; appId = 'app-3'; displayName = 'Old Reporting'; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'remediated'; riskDetail = 'none'
                    riskLastUpdatedDateTime = '2026-10-03T00:00:00Z'
                },
                [pscustomobject]@{
                    id = 'sp-4'; appId = 'app-4'; displayName = 'Legacy Connector'; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'dismissed'; riskDetail = 'adminDismissedAllRiskForServicePrincipal'
                    riskLastUpdatedDateTime = '2026-10-04T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeTrue
        $script:TestResult | Should -Match 'Well done'
    }

    It 'reports only the unremediated service principals in a mixed set' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'sp-1'; appId = 'app-1'; displayName = 'Contoso Sync'; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'atRisk'; riskDetail = 'none'
                    riskLastUpdatedDateTime = '2026-10-01T00:00:00Z'
                },
                [pscustomobject]@{
                    id = 'sp-3'; appId = 'app-3'; displayName = 'Old Reporting'; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'remediated'; riskDetail = 'none'
                    riskLastUpdatedDateTime = '2026-10-03T00:00:00Z'
                }
            )
        }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
        $script:TestResult | Should -Match 'Contoso Sync'
        $script:TestResult | Should -Not -Match 'Old Reporting'
        $script:TestResult | Should -Match 'Found 1 medium-risk'
    }

    It 'shows (unnamed) for a service principal with no display name' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'sp-5'; appId = 'app-5'; displayName = ''; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'atRisk'; riskDetail = 'none'
                    riskLastUpdatedDateTime = $null
                }
            )
        }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
        $script:TestResult | Should -Match '\(unnamed\)'
        $script:TestResult | Should -Match 'Unknown'
    }

    It 'passes the unremediated service principals to the report as affected objects' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'sp-1'; appId = 'app-1'; displayName = 'Alpha App'; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'atRisk'; riskDetail = 'none'
                    riskLastUpdatedDateTime = '2026-10-01T00:00:00Z'
                },
                [pscustomobject]@{
                    id = 'sp-2'; appId = 'app-2'; displayName = 'Bravo App'; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'confirmedCompromised'; riskDetail = 'none'
                    riskLastUpdatedDateTime = '2026-10-02T00:00:00Z'
                }
            )
        } -ParameterFilter { $RelativeUri -eq 'identityProtection/riskyServicePrincipals' }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
        $script:GraphObjectType | Should -BeNullOrEmpty
        @($script:GraphObjects).Count | Should -Be 2
        @($script:GraphObjects.id) | Should -Be @('sp-1', 'sp-2')
        @($script:GraphObjects.displayName) | Should -Be @('Alpha App', 'Bravo App')
        @($script:GraphObjects | ForEach-Object { $_.'@odata.type' }) | Should -Be @('#microsoft.graph.servicePrincipal', '#microsoft.graph.servicePrincipal')
    }

    It 'passes no affected objects when no service principal is left unremediated' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() } -ParameterFilter { $RelativeUri -eq 'identityProtection/riskyServicePrincipals' }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeTrue
        $script:GraphObjects | Should -BeNullOrEmpty
    }

    It 'skips as NotAuthorized on a 403 from Graph' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw '403 Forbidden: Authorization_RequestDenied' }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeNullOrEmpty
        $script:SkippedBecause | Should -Be 'NotAuthorized'
    }

    It 'lets an unexpected failure throw so the engine records it as Error' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Service unavailable' }

        { Test-MtEntraUnremediatedMediumRiskServicePrincipal } | Should -Throw '*Service unavailable*'
    }

    It 'lets a failure that only mentions authorization throw, because it is not a 403' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Authorization service unavailable' }

        { Test-MtEntraUnremediatedMediumRiskServicePrincipal } | Should -Throw '*Authorization service unavailable*'
        $script:SkippedBecause | Should -BeNullOrEmpty
    }

    It 'shows Unknown for a risk date that does not parse' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            return @(
                [pscustomobject]@{
                    id = 'sp-1'; appId = 'app-1'; displayName = 'Alpha App'; servicePrincipalType = 'Application'
                    riskLevel = 'medium'; riskState = 'atRisk'; riskDetail = 'none'
                    riskLastUpdatedDateTime = 'not a date'
                }
            )
        } -ParameterFilter { $RelativeUri -eq 'identityProtection/riskyServicePrincipals' }

        Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
        $script:TestResult | Should -Match '\| atRisk \| none \| Unknown \| None \|'
    }

    Context 'Privileged service principals at risk' {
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
                        id = 'sp-1'; appId = 'app-1'; displayName = 'Contoso Sync'; servicePrincipalType = 'Application'
                        riskLevel = 'medium'; riskState = 'atRisk'; riskDetail = 'none'
                        riskLastUpdatedDateTime = '2026-10-01T00:00:00Z'
                    },
                    [pscustomobject]@{
                        id = 'sp-2'; appId = 'app-2'; displayName = 'Fabrikam Backup'; servicePrincipalType = 'Application'
                        riskLevel = 'medium'; riskState = 'atRisk'; riskDetail = 'none'
                        riskLastUpdatedDateTime = '2026-10-02T00:00:00Z'
                    }
                )
            } -ParameterFilter { $RelativeUri -eq 'identityProtection/riskyServicePrincipals' }

            Mock -ModuleName Maester Get-MtRoleInfo {
                return [pscustomobject]@{ IsPrivileged = ($RoleName -eq 'GlobalAdministrator') }
            }
        }

        It 'lists the role first when an at-risk service principal holds a privileged role' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'sp-2'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }

            Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
            $script:Severity | Should -BeNullOrEmpty
            $script:TestResult | Should -Match 'Global Administrator'
            $script:TestResult | Should -Match '1 of them hold a privileged directory role'
            # The privileged service principal is listed first.
            $script:TestResult.IndexOf('Fabrikam Backup') | Should -BeLessThan $script:TestResult.IndexOf('Contoso Sync')
        }

        It 'treats a PIM-eligible privileged role as privileged' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'sp-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Eligible' })
                    EligibleChecked = $true
                }
            }

            Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
            $script:Severity | Should -BeNullOrEmpty
            $script:TestResult | Should -Match 'Global Administrator \\\(eligible\\\)'
        }

        It 'does not list a non-privileged role' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'sp-1'; roleDefinitionId = 'role-dr'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }

            Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
            $script:Severity | Should -BeNullOrEmpty
            $script:TestResult | Should -Not -Match 'Directory Readers'
        }

        It 'notes when PIM-eligible assignments could not be read' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{ Assignments = @(); EligibleChecked = $false }
            }

            Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
            $script:TestResult | Should -Match 'PIM-eligible role assignments were not checked'
        }

        It 'still reports the service principals when role assignments cannot be read' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment { throw 'Forbidden' }

            Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
            $script:TestResult | Should -Match 'Contoso Sync'
            $script:TestResult | Should -Match 'privileged service principals were not identified'
            $script:Severity | Should -BeNullOrEmpty
        }

        It 'lists a privileged role held through a role-assignable group the service principal is a member of' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @([pscustomobject]@{ principalId = 'group-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' })
                    EligibleChecked = $true
                }
            }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{ id = 'group-1'; displayName = 'Tier 0 Apps' })
            } -ParameterFilter { $RelativeUri -eq 'groups' }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{ '@odata.type' = '#microsoft.graph.group'; id = 'group-1' })
            } -ParameterFilter { $RelativeUri -eq 'servicePrincipals/sp-2/memberOf' }
            Mock -ModuleName Maester Invoke-MtGraphRequest { return @() } -ParameterFilter { $RelativeUri -eq 'servicePrincipals/sp-1/memberOf' }

            Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
            $script:TestResult | Should -Match 'Global Administrator via group Tier 0 Apps'
            $script:TestResult | Should -Match '1 of them hold a privileged directory role'
            $script:TestResult.IndexOf('Fabrikam Backup') | Should -BeLessThan $script:TestResult.IndexOf('Contoso Sync')
            $script:TestResult | Should -Not -Match 'may be missing'
        }

        It 'keeps the direct role and adds a note when group memberships cannot be read' {
            Mock -ModuleName Maester Get-MtDirectoryRoleAssignment {
                return [pscustomobject]@{
                    Assignments     = @(
                        [pscustomobject]@{ principalId = 'sp-2'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' },
                        [pscustomobject]@{ principalId = 'group-1'; roleDefinitionId = 'role-ga'; AssignmentType = 'Active' }
                    )
                    EligibleChecked = $true
                }
            }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                return @([pscustomobject]@{ id = 'group-1'; displayName = 'Tier 0 Apps' })
            } -ParameterFilter { $RelativeUri -eq 'groups' }
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw '403 Forbidden' } -ParameterFilter { $RelativeUri -like 'servicePrincipals/*/memberOf' }

            Test-MtEntraUnremediatedMediumRiskServicePrincipal | Should -BeFalse
            $script:TestResult | Should -Match '1 of them hold a privileged directory role'
            $script:TestResult | Should -Match 'roles held through a group may be missing'
        }
    }
}
