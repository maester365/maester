BeforeAll {
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    # Check functions that became native tests are not exported.
    Use-MtModuleFunction -Name Test-MtPrivPermanentDirectoryRole
}

Describe 'Test-MtPrivPermanentDirectoryRole' {
    BeforeEach {
        Mock -ModuleName Maester Get-MgContext {
            return [pscustomobject]@{ TenantId = 'tenant-id' }
        }
        Mock -ModuleName Maester Add-MtTestResultDetail
        Mock -ModuleName Maester Get-MtEamClassification {
            return @{
                'control-plane-role'   = 'ControlPlane'
                'management-plane-role' = 'ManagementPlane'
            }
        }
        Mock -ModuleName Maester Invoke-WebRequest
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            if ($RelativeUri -like 'roleManagement/directory/roleAssignments*') {
                return @(
                    [pscustomobject]@{
                        roleDefinitionId = 'control-plane-role'
                        principalId      = 'user-1'
                        directoryScopeId = '/'
                        principal        = [pscustomobject]@{
                            userType       = 'Guest'
                            displayName    = 'Guest User'
                            id             = 'user-1'
                            '@odata.type'  = '#microsoft.graph.user'
                        }
                    }
                    [pscustomobject]@{
                        roleDefinitionId = 'management-plane-role'
                        principalId      = 'user-2'
                        directoryScopeId = '/'
                        principal        = [pscustomobject]@{
                            userType       = 'Guest'
                            displayName    = 'Management User'
                            id             = 'user-2'
                            '@odata.type'  = '#microsoft.graph.user'
                        }
                    }
                )
            }

            return @(
                [pscustomobject]@{ templateId = 'control-plane-role'; displayName = 'Control Plane Role' }
                [pscustomobject]@{ templateId = 'management-plane-role'; displayName = 'Management Plane Role' }
            )
        }
    }

    It 'uses the checked-in classification and does not call GitHub at test time' {
        $result = Test-MtPrivPermanentDirectoryRole -FilteredAccessLevel ControlPlane -FilterPrincipal ExternalUser

        $result | Should -BeTrue
        Should -Invoke Get-MtEamClassification -ModuleName Maester -Exactly 1
        Should -Invoke Invoke-WebRequest -ModuleName Maester -Times 0
        Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Exactly 2
    }

    It 'skips when the checked-in classification cannot be initialized' {
        Mock -ModuleName Maester Get-MtEamClassification { throw 'classification unavailable' }

        $result = Test-MtPrivPermanentDirectoryRole -FilteredAccessLevel ControlPlane -FilterPrincipal ExternalUser -ErrorAction SilentlyContinue

        $result | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -ParameterFilter { $SkippedBecause -eq 'Error' }
    }

    It 'honors changing pipeline tiers and loads classification once' {
        $results = @(
            [pscustomobject]@{ FilterPrincipal = 'ExternalUser'; FilteredAccessLevel = 'ControlPlane' }
            [pscustomobject]@{ FilterPrincipal = 'ExternalUser'; FilteredAccessLevel = 'ManagementPlane' }
        ) | Test-MtPrivPermanentDirectoryRole
        $results.Count | Should -Be 2
        $results | Should -Not -Contain $false
        Should -Invoke Get-MtEamClassification -ModuleName Maester -Exactly 1
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly 1 -ParameterFilter {
            $Result -match 'Guest User' -and $Result -notmatch 'Management User'
        }
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly 1 -ParameterFilter {
            $Result -match 'Management User' -and $Result -notmatch 'Guest User'
        }
    }

    It 'skips an empty classification instead of reporting no assignments' {
        Mock -ModuleName Maester Get-MtEamClassification { @{} }
        Test-MtPrivPermanentDirectoryRole -FilteredAccessLevel ControlPlane -FilterPrincipal ExternalUser -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }

    It 'honors ErrorAction <Action> when classification fails' -ForEach @(
        @{ Action = 'SilentlyContinue'; ExpectedErrors = 0 }
        @{ Action = 'Continue'; ExpectedErrors = 1 }
    ) {
        Mock -ModuleName Maester Get-MtEamClassification { throw 'classification unavailable' }
        $output = @(Test-MtPrivPermanentDirectoryRole -FilteredAccessLevel ControlPlane -FilterPrincipal ExternalUser -ErrorAction $Action 2>&1)
        @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }).Count | Should -Be $ExpectedErrors
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
    }

    It 'honors ErrorAction Stop when classification fails' {
        Mock -ModuleName Maester Get-MtEamClassification { throw 'classification unavailable' }
        { Test-MtPrivPermanentDirectoryRole -FilteredAccessLevel ControlPlane -FilterPrincipal ExternalUser -ErrorAction Stop } |
            Should -Throw '*classification unavailable*'
    }

    Context 'role assigned to a group' {
        BeforeAll {
            function Get-HttpError ([int]$StatusCode) {
                $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]$StatusCode)
                [Microsoft.PowerShell.Commands.HttpResponseException]::new("Response status code does not indicate success: $StatusCode.", $response)
            }
        }

        BeforeEach {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                [pscustomobject]@{
                    roleDefinitionId = 'control-plane-role'
                    principalId      = 'group-1'
                    directoryScopeId = '/'
                    principal        = [pscustomobject]@{ id = 'group-1'; displayName = 'Admins'; '@odata.type' = '#microsoft.graph.group' }
                }
            } -ParameterFilter { $RelativeUri -like 'roleManagement/directory/roleAssignments*' }
        }

        It 'reports a <FilterPrincipal> who holds the role through the group' -ForEach @(
            @{ FilterPrincipal = 'ExternalUser'; Properties = @{ userType = 'Guest' } }
            @{ FilterPrincipal = 'HybridUser'; Properties = @{ onPremisesImmutableId = 'immutable-id'; onPremisesSyncEnabled = $true } }
            @{ FilterPrincipal = 'UserMailbox'; Properties = @{ provisionedPlans = @([pscustomobject]@{ capabilityStatus = 'Enabled'; service = 'exchange' }) } }
        ) {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                [pscustomobject](@{ id = 'user-3'; displayName = 'Group Member'; '@odata.type' = '#microsoft.graph.user' } + $Properties)
                # Not a user, so it is not reported, although it has the properties the filter reads.
                [pscustomobject](@{ id = 'sp-1'; displayName = 'Group App'; '@odata.type' = '#microsoft.graph.servicePrincipal' } + $Properties)
            } -ParameterFilter { $RelativeUri -eq 'groups/group-1/members' -and $ApiVersion -eq 'beta' }

            Test-MtPrivPermanentDirectoryRole -FilteredAccessLevel ControlPlane -FilterPrincipal $FilterPrincipal | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly 1 -ParameterFilter {
                $Result -match '\[Group Member\]\(https://portal\.azure\.com/.+/userId/user-3\) with Control Plane Role on scope directory \(tenant-wide\) via group Admins' -and
                $Result -notmatch 'Group App'
            }
        }

        It 'passes when no member of the group matches' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                [pscustomobject]@{ id = 'user-3'; displayName = 'Group Member'; '@odata.type' = '#microsoft.graph.user'; userType = 'Member'; onPremisesSyncEnabled = $null }
            } -ParameterFilter { $RelativeUri -eq 'groups/group-1/members' }

            Test-MtPrivPermanentDirectoryRole -FilteredAccessLevel ControlPlane -FilterPrincipal HybridUser | Should -BeFalse
        }

        It 'skips a group that is not in the tenant and checks the next one' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                foreach ($id in 'group-1', 'group-2') {
                    [pscustomobject]@{
                        roleDefinitionId = 'control-plane-role'
                        principalId      = $id
                        directoryScopeId = '/'
                        principal        = [pscustomobject]@{ id = $id; displayName = $id; '@odata.type' = '#microsoft.graph.group' }
                    }
                }
            } -ParameterFilter { $RelativeUri -like 'roleManagement/directory/roleAssignments*' }
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw (Get-HttpError 404) } -ParameterFilter { $RelativeUri -eq 'groups/group-1/members' }
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                [pscustomobject]@{ id = 'user-3'; displayName = 'Group Member'; '@odata.type' = '#microsoft.graph.user'; userType = 'Guest' }
            } -ParameterFilter { $RelativeUri -eq 'groups/group-2/members' }

            Test-MtPrivPermanentDirectoryRole -FilteredAccessLevel ControlPlane -FilterPrincipal ExternalUser | Should -BeTrue
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly 1 -ParameterFilter { $Result -match 'Group Member.+via group group-2' }
        }

        It 'does not read group members for service principal checks' {
            Test-MtPrivPermanentDirectoryRole -FilteredAccessLevel ControlPlane -FilterPrincipal ServicePrincipalClientSecret | Should -BeFalse
            Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Times 0 -ParameterFilter { $RelativeUri -like 'groups/*' }
        }

        It 'skips with an error when the members cannot be read' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw (Get-HttpError 403) } -ParameterFilter { $RelativeUri -eq 'groups/group-1/members' }

            Test-MtPrivPermanentDirectoryRole -FilteredAccessLevel ControlPlane -FilterPrincipal ExternalUser -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
            Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Exactly 1 -ParameterFilter { $SkippedBecause -eq 'Error' }
        }
    }
}
