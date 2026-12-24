BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    Use-MtModuleFunction -Name @(
        'Get-MtExoMailboxAppRoleAssignment'
        'Get-MtExoRestrictAccessPolicyAppId'
        'Get-MtExoAppRbacAssignment'
        'Test-MtExoPermissionCoverage'
    )

    # ExchangeOnlineManagement is optional; provide stubs so the Exchange cmdlets can be mocked when it is not installed.
    if (-not (Get-Command Get-ManagementRoleAssignment -ErrorAction SilentlyContinue)) {
        function global:Get-ManagementRoleAssignment {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RoleAssigneeType', Justification = 'Stub signature only; Mock binds -RoleAssigneeType from it.')]
            param($RoleAssigneeType)
        }
        $script:removeExoStub = $true
    }
    if (-not (Get-Command Get-ApplicationAccessPolicy -ErrorAction SilentlyContinue)) {
        function global:Get-ApplicationAccessPolicy { param() }
        $script:removeAapStub = $true
    }

    $script:GraphAppId = '00000003-0000-0000-c000-000000000000'
    $script:ExchangeAppId = '00000002-0000-0ff1-ce00-000000000000'
}

AfterAll {
    if ($script:removeExoStub) {
        Remove-Item -Path Function:\Get-ManagementRoleAssignment -ErrorAction SilentlyContinue
    }
    if ($script:removeAapStub) {
        Remove-Item -Path Function:\Get-ApplicationAccessPolicy -ErrorAction SilentlyContinue
    }
}

Describe 'Get-MtExoMailboxAppRoleAssignment' {
    BeforeEach {
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw "Unexpected Graph request: $RelativeUri" }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -eq 'servicePrincipals' -and $Filter -eq "appId eq '00000003-0000-0000-c000-000000000000'"
        } {
            [pscustomobject]@{
                Id          = 'graph-sp'
                DisplayName = 'Microsoft Graph'
                AppRoles    = @(
                    [pscustomobject]@{ Id = 'mail-read-role'; Value = 'Mail.Read' }
                    [pscustomobject]@{ Id = 'user-read-all-role'; Value = 'User.Read.All' }
                )
            }
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -eq 'servicePrincipals' -and $Filter -eq "appId eq '00000002-0000-0ff1-ce00-000000000000'"
        } {
            [pscustomobject]@{
                Id          = 'exchange-sp'
                DisplayName = 'Office 365 Exchange Online'
                AppRoles    = @(
                    [pscustomobject]@{ Id = 'ews-role'; Value = 'full_access_as_app' }
                    [pscustomobject]@{ Id = 'exchange-manage-role'; Value = 'Exchange.ManageAsApp' }
                )
            }
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -eq 'servicePrincipals' -and -not $Filter
        } {
            [pscustomobject]@{ Id = 'app-sp'; AppId = 'mail-app'; DisplayName = 'Contoso Mail App' }
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }
    }

    It 'Resolves each role on the API the assignment points to' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'ews-role'; ResourceId = 'exchange-sp' }
                # Microsoft Graph's Mail.Read role ID, but assigned on another API: it is not Mail.Read there.
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'mail-read-role'; ResourceId = 'other-api-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        $results = @(Get-MtExoMailboxAppRoleAssignment)

        $results | Should -HaveCount 2
        $results[0].Permission | Should -Be 'Mail.Read'
        $results[0].ApiAppId | Should -Be $script:GraphAppId
        $results[0].Api | Should -Be 'Microsoft Graph'
        $results[0].Resolved | Should -BeTrue
        $results[0].PolicyRestrictable | Should -BeTrue
        $results[0].ServicePrincipal.AppId | Should -Be 'mail-app'
        $results[1].Permission | Should -Be 'full_access_as_app'
        $results[1].ApiAppId | Should -Be $script:ExchangeAppId
        $results[1].PolicyRestrictable | Should -BeTrue
    }

    It 'Returns a role the API does not define as unresolved instead of dropping it' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'unknown-role'; ResourceId = 'graph-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        $results = @(Get-MtExoMailboxAppRoleAssignment)

        $results | Should -HaveCount 1
        $results[0].Resolved | Should -BeFalse
        $results[0].Permission | Should -BeNullOrEmpty
        $results[0].PolicyRestrictable | Should -BeFalse
        $results[0].Api | Should -Be 'Microsoft Graph'
        $results[0].AppRoleId | Should -Be 'unknown-role'
    }

    It 'Leaves out the default access role' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = '00000000-0000-0000-0000-000000000000'; ResourceId = 'graph-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        @(Get-MtExoMailboxAppRoleAssignment) | Should -HaveCount 0
    }

    It 'Marks <Permission> as a permission an application access policy cannot restrict' -ForEach @(
        @{ Permission = 'User.Read.All'; RoleId = 'user-read-all-role'; ResourceId = 'graph-sp' }
        @{ Permission = 'Exchange.ManageAsApp'; RoleId = 'exchange-manage-role'; ResourceId = 'exchange-sp' }
    ) {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = $RoleId; ResourceId = $ResourceId }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        $results = @(Get-MtExoMailboxAppRoleAssignment)

        $results | Should -HaveCount 1
        $results[0].Permission | Should -Be $Permission
        $results[0].Resolved | Should -BeTrue
        $results[0].PolicyRestrictable | Should -BeFalse
    }

    It 'Reads the assignments from the two APIs instead of from each service principal' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -eq 'servicePrincipals' -and -not $Filter
        } {
            [pscustomobject]@{ Id = 'app-sp'; AppId = 'mail-app'; DisplayName = 'Contoso Mail App' }
            [pscustomobject]@{ Id = 'no-grants-sp'; AppId = 'no-grants-app'; DisplayName = 'No Grants App' }
            [pscustomobject]@{ Id = 'second-sp'; AppId = 'second-app'; DisplayName = 'Second App' }
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'second-sp'; AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
                [pscustomobject]@{ PrincipalId = 'second-sp'; AppRoleId = 'ews-role'; ResourceId = 'exchange-sp' }
                # A user or group assigned to the API is not a service principal, so it is left out.
                [pscustomobject]@{ PrincipalId = 'user-1'; AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        $results = @(Get-MtExoMailboxAppRoleAssignment)

        $results | ForEach-Object { "$($_.ServicePrincipal.AppId): $($_.Permission)" } |
            Should -Be @('mail-app: Mail.Read', 'second-app: Mail.Read', 'second-app: full_access_as_app')
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 2 -Exactly -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        }
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0 -Exactly -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignments'
        }
    }

    It 'Reads only the service principals it is given' {
        $given = [pscustomobject]@{ Id = 'given-sp'; AppId = 'given-app'; DisplayName = 'Given App' }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -eq 'servicePrincipals/given-sp/appRoleAssignments'
        } {
            [pscustomobject]@{ AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
        }

        $results = @(Get-MtExoMailboxAppRoleAssignment -ServicePrincipal $given)

        $results | Should -HaveCount 1
        $results[0].ServicePrincipal.AppId | Should -Be 'given-app'
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0 -Exactly -ParameterFilter {
            $RelativeUri -eq 'servicePrincipals' -and -not $Filter
        }
    }

    It 'Reads no service principals when it is given an empty list or $null' {
        @(Get-MtExoMailboxAppRoleAssignment -ServicePrincipal @()) | Should -HaveCount 0
        @(Get-MtExoMailboxAppRoleAssignment -ServicePrincipal $null) | Should -HaveCount 0
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0 -Exactly -ParameterFilter {
            $RelativeUri -eq 'servicePrincipals' -and -not $Filter
        }
    }

    It 'Returns an unresolved role on Office 365 Exchange Online with that API name' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'unknown-role'; ResourceId = 'exchange-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        $results = @(Get-MtExoMailboxAppRoleAssignment)

        $results | Should -HaveCount 1
        $results[0].Resolved | Should -BeFalse
        $results[0].Api | Should -Be 'Office 365 Exchange Online'
        $results[0].ApiAppId | Should -Be $script:ExchangeAppId
    }

    It 'Resolves roles only on the APIs it is asked for' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'ews-role'; ResourceId = 'exchange-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        $results = @(Get-MtExoMailboxAppRoleAssignment -ApiAppId $script:GraphAppId)

        $results | Should -HaveCount 1
        $results[0].Permission | Should -Be 'Mail.Read'
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0 -Exactly -ParameterFilter {
            $Filter -eq "appId eq '00000002-0000-0ff1-ce00-000000000000'"
        }
    }

    It 'Still resolves Microsoft Graph roles when the tenant has no Office 365 Exchange Online service principal' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -eq 'servicePrincipals' -and $Filter -eq "appId eq '00000002-0000-0ff1-ce00-000000000000'"
        } { @() }

        $results = @(Get-MtExoMailboxAppRoleAssignment)

        $results | Should -HaveCount 1
        $results[0].Permission | Should -Be 'Mail.Read'
    }

    It 'Propagates Graph errors instead of treating unreadable assignments as empty' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } { throw 'Graph unavailable' }

        { Get-MtExoMailboxAppRoleAssignment } | Should -Throw '*Graph unavailable*'
    }

    It 'Rejects an API it has no permission list for' {
        { Get-MtExoMailboxAppRoleAssignment -ApiAppId 'some-other-api' } |
            Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }
}

Describe 'Get-MtExoRestrictAccessPolicyAppId' {
    It 'Returns the app IDs of RestrictAccess policies only' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            [pscustomobject]@{ AppId = @('app-1', 'app-2'); AccessRight = 'RestrictAccess' }
            [pscustomobject]@{ AppId = @('app-3'); AccessRight = 'DenyAccess' }
            [pscustomobject]@{ AppId = @('app-4') }
        }

        $appIds = @(Get-MtExoRestrictAccessPolicyAppId)

        $appIds | Should -HaveCount 2
        $appIds | Should -Contain 'app-1'
        $appIds | Should -Contain 'app-2'
    }

    It 'Leaves out a RestrictAccess policy that names no app' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            [pscustomobject]@{ AppId = $null; AccessRight = 'RestrictAccess' }
            [pscustomobject]@{ AppId = ''; AccessRight = 'RestrictAccess' }
        }

        @(Get-MtExoRestrictAccessPolicyAppId) | Should -HaveCount 0
    }

    It "Returns '*' for a RestrictAccess policy that applies to every application" {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            [pscustomobject]@{ AppId = '*'; AccessRight = 'RestrictAccess' }
        }

        $appIds = @(Get-MtExoRestrictAccessPolicyAppId)

        $appIds | Should -HaveCount 1
        $appIds[0] | Should -Be '*'
    }

    It 'Returns nothing when Exchange answers in English that no policies exist' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy { throw "The object couldn't be found." }

        @(Get-MtExoRestrictAccessPolicyAppId) | Should -HaveCount 0
    }

    It 'Returns nothing when Exchange answers in another language that no policies exist' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            $exception = [System.Exception]::new('Der Vorgang konnte nicht ausgeführt werden, weil das Objekt nicht gefunden wurde.')
            $exception.Data['RemoteException'] = [pscustomobject]@{
                TypeName = 'Microsoft.Exchange.Configuration.Tasks.ManagementObjectNotFoundException'
            }
            throw $exception
        }

        @(Get-MtExoRestrictAccessPolicyAppId) | Should -HaveCount 0
    }

    It 'Throws other Exchange errors instead of returning no policies' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy { throw 'Access denied' }

        { Get-MtExoRestrictAccessPolicyAppId } | Should -Throw '*Access denied*'
    }

    It 'Throws other structured Exchange REST errors' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            $exception = [System.Exception]::new('Zugriff verweigert.')
            $exception.Data['RemoteException'] = [pscustomobject]@{ TypeName = 'SomeOtherServerException' }
            throw $exception
        }

        { Get-MtExoRestrictAccessPolicyAppId } | Should -Throw '*Zugriff verweigert*'
    }
}

Describe 'Get-MtExoAppRbacAssignment' {
    It 'Returns enabled application role assignments only' {
        Mock -ModuleName Maester Get-ManagementRoleAssignment {
            [pscustomobject]@{ App = 'app-1'; Role = 'Application Mail.Read'; Enabled = $true; CustomResourceScope = 'Sales mailboxes' }
            [pscustomobject]@{ App = 'app-1'; Role = 'Application Mail.Send'; Enabled = $false; CustomResourceScope = 'Sales mailboxes' }
            [pscustomobject]@{ App = 'app-1'; Role = 'Mail Recipients'; Enabled = $true }
        }

        $results = @(Get-MtExoAppRbacAssignment)

        $results | Should -HaveCount 1
        $results[0].App | Should -Be 'app-1'
        $results[0].Role | Should -Be 'Application Mail.Read'
        $results[0].Permissions -join ', ' | Should -Be 'Mail.Read'
        $results[0].Scope | Should -Be 'Sales mailboxes'
    }

    It 'Maps <Role> to the permissions it grants' -ForEach @(
        @{ Role = 'Application Exchange Full Access'; Expected = @('Mail.ReadWrite', 'Mail.Send', 'MailboxSettings.ReadWrite', 'Calendars.ReadWrite', 'Contacts.ReadWrite') }
        @{ Role = 'Application Mail Full Access'; Expected = @('Mail.ReadWrite', 'Mail.Send') }
        @{ Role = 'Application MailboxItem.Read'; Expected = @('MailboxItem.Read.All') }
        @{ Role = 'Application Calendars.Read'; Expected = @('Calendars.Read') }
        @{ Role = 'Application EWS.AccessAsApp'; Expected = @('EWS.AccessAsApp') }
    ) {
        Mock -ModuleName Maester Get-ManagementRoleAssignment {
            [pscustomobject]@{ App = 'app-1'; Role = $Role; Enabled = $true; CustomResourceScope = 'Sales mailboxes' }
        }

        @(Get-MtExoAppRbacAssignment)[0].Permissions -join ', ' | Should -Be ($Expected -join ', ')
    }

    It 'Returns the <Name> as the scope' -ForEach @(
        @{ Name = 'custom resource scope'; Assignment = @{ CustomResourceScope = 'Sales mailboxes' }; Expected = 'Sales mailboxes' }
        @{ Name = 'administrative unit'; Assignment = @{ RecipientAdministrativeUnitScope = 'Europe AU' }; Expected = 'Europe AU' }
        @{ Name = 'group'; Assignment = @{ RecipientGroupScope = 'Finance group' }; Expected = 'Finance group' }
    ) {
        Mock -ModuleName Maester Get-ManagementRoleAssignment {
            $properties = @{ App = 'app-1'; Role = 'Application Mail.Read'; Enabled = $true } + $Assignment
            [pscustomobject]$properties
        }

        @(Get-MtExoAppRbacAssignment)[0].Scope | Should -Be $Expected
    }

    It 'Returns the custom resource scope first, then the administrative unit, then the group' {
        Mock -ModuleName Maester Get-ManagementRoleAssignment {
            [pscustomobject]@{ App = 'app-1'; Role = 'Application Mail.Read'; Enabled = $true; CustomResourceScope = 'Sales mailboxes'; RecipientAdministrativeUnitScope = 'Europe AU'; RecipientGroupScope = 'Finance group' }
            [pscustomobject]@{ App = 'app-2'; Role = 'Application Mail.Read'; Enabled = $true; RecipientAdministrativeUnitScope = 'Europe AU'; RecipientGroupScope = 'Finance group' }
        }

        $results = @(Get-MtExoAppRbacAssignment)

        $results | Should -HaveCount 2
        $results[0].Scope | Should -Be 'Sales mailboxes'
        $results[1].Scope | Should -Be 'Europe AU'
    }

    It 'Asks Exchange only for assignments made to service principals' {
        Mock -ModuleName Maester Get-ManagementRoleAssignment { @() }

        @(Get-MtExoAppRbacAssignment) | Should -HaveCount 0
        Should -Invoke -ModuleName Maester Get-ManagementRoleAssignment -Times 1 -Exactly -ParameterFilter {
            $RoleAssigneeType -eq 'ServicePrincipal'
        }
    }

    It 'Returns no scope for an assignment that sets none' {
        Mock -ModuleName Maester Get-ManagementRoleAssignment {
            [pscustomobject]@{ App = 'app-1'; Role = 'Application Mail.Read'; Enabled = $true }
        }

        $results = @(Get-MtExoAppRbacAssignment)

        $results | Should -HaveCount 1
        $results[0].Scope | Should -BeNullOrEmpty
    }

    It 'Throws Exchange errors instead of returning no assignments' {
        Mock -ModuleName Maester Get-ManagementRoleAssignment { throw 'Access denied' }

        { Get-MtExoAppRbacAssignment } | Should -Throw '*Access denied*'
    }
}

Describe 'Test-MtExoPermissionCoverage' {
    It 'Returns <Expected> for a <Grant> grant and <Permission>' -ForEach @(
        @{ Grant = 'Mail.Read'; Permission = 'Mail.Read'; Expected = $true }
        @{ Grant = 'Mail.ReadWrite'; Permission = 'Mail.Read'; Expected = $true }
        @{ Grant = 'Mail.ReadWrite'; Permission = 'Mail.ReadBasic'; Expected = $true }
        @{ Grant = 'Mail.ReadBasic.All'; Permission = 'Mail.ReadBasic'; Expected = $true }
        @{ Grant = 'Mail.Read'; Permission = 'Mail.ReadBasic'; Expected = $true }
        @{ Grant = 'MailboxSettings.ReadWrite'; Permission = 'MailboxSettings.Read'; Expected = $true }
        @{ Grant = 'Calendars.ReadWrite'; Permission = 'Calendars.Read'; Expected = $true }
        @{ Grant = 'Contacts.ReadWrite'; Permission = 'Contacts.Read'; Expected = $true }
        @{ Grant = 'MailboxFolder.ReadWrite.All'; Permission = 'MailboxFolder.Read.All'; Expected = $true }
        @{ Grant = 'MailboxItem.ReadWrite.All'; Permission = 'MailboxItem.Read.All'; Expected = $true }
        @{ Grant = 'MailboxConfigItem.ReadWrite'; Permission = 'MailboxConfigItem.Read'; Expected = $true }
        @{ Grant = 'Mail.Read'; Permission = 'Mail.ReadWrite'; Expected = $false }
        @{ Grant = 'Mail.ReadBasic'; Permission = 'Mail.Read'; Expected = $false }
        @{ Grant = 'Mail.Send'; Permission = 'Mail.Read'; Expected = $false }
        @{ Grant = 'Mail.ReadWrite'; Permission = 'Mail.Send'; Expected = $false }
    ) {
        Test-MtExoPermissionCoverage -Grant $Grant -Permission $Permission | Should -Be $Expected
    }
}
