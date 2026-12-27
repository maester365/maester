BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    Use-MtModuleFunction -Name Test-MtExoAppRbacCandidate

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
}

AfterAll {
    if ($script:removeExoStub) {
        Remove-Item -Path Function:\Get-ManagementRoleAssignment -ErrorAction SilentlyContinue
    }
    if ($script:removeAapStub) {
        Remove-Item -Path Function:\Get-ApplicationAccessPolicy -ErrorAction SilentlyContinue
    }
}

Describe 'Test-MtExoAppRbacCandidate' {
    BeforeEach {
        $script:Result = $null
        $script:Investigate = $false
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result, [switch] $Investigate)
            $script:Result = $Result
            $script:Investigate = $Investigate.IsPresent
        }
        Mock -ModuleName Maester Get-MtLinkServicePrincipal { 'Contoso Mail App' }
        # By default a RestrictAccess policy limits the app, and the app has no RBAC for Applications assignment.
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            [pscustomobject]@{ AppId = @('mail-app'); AccessRight = 'RestrictAccess' }
        }
        Mock -ModuleName Maester Get-ManagementRoleAssignment { @() }
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw "Unexpected Graph request: $RelativeUri" }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -eq 'servicePrincipals' -and $Filter -eq "appId eq '00000003-0000-0000-c000-000000000000'"
        } {
            [pscustomobject]@{
                Id          = 'graph-sp'
                DisplayName = 'Microsoft Graph'
                AppRoles    = @(
                    [pscustomobject]@{ Id = 'mail-read-role'; Value = 'Mail.Read' }
                    [pscustomobject]@{ Id = 'mail-readwrite-role'; Value = 'Mail.ReadWrite' }
                    [pscustomobject]@{ Id = 'mail-send-role'; Value = 'Mail.Send' }
                    [pscustomobject]@{ Id = 'mailboxitem-read-role'; Value = 'MailboxItem.Read.All' }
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

    It 'Fails when a RestrictAccess policy is the only limit on an app''s mailbox permission' {
        Test-MtExoAppRbacCandidate | Should -BeFalse
        $script:Investigate | Should -BeFalse
        $script:Result | Should -Match ([regex]::Escape('| Contoso Mail App | mail-app | Mail.Read |'))
        $script:Result | Should -Match 'should move to RBAC for Applications'
    }

    It 'Passes without reading Microsoft Graph when no application access policy exists' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy { throw "The object couldn't be found." }

        Test-MtExoAppRbacCandidate | Should -BeTrue
        $script:Result | Should -BeLike 'Well done.*'
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0 -Exactly
    }

    It 'Reads the localized Exchange REST answer for no policies as no policies' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            $exception = [System.Exception]::new('Der Vorgang konnte nicht ausgeführt werden, weil das Objekt nicht gefunden wurde.')
            $exception.Data['RemoteException'] = [pscustomobject]@{
                TypeName = 'Microsoft.Exchange.Configuration.Tasks.ManagementObjectNotFoundException'
            }
            throw $exception
        }

        Test-MtExoAppRbacCandidate | Should -BeTrue
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0 -Exactly
    }

    It 'Passes when the only policy is DenyAccess, which MT.1058 reports' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            [pscustomobject]@{ AppId = @('mail-app'); AccessRight = 'DenyAccess' }
        }

        Test-MtExoAppRbacCandidate | Should -BeTrue
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0 -Exactly
    }

    It 'Passes when the RestrictAccess policy names another app' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            [pscustomobject]@{ AppId = @('other-app'); AccessRight = 'RestrictAccess' }
        }

        Test-MtExoAppRbacCandidate | Should -BeTrue
        $script:Result | Should -BeExactly 'Well done. No app relies only on an application access policy to limit its mailbox permissions.'
    }

    It 'Fails when a RestrictAccess policy applies to every application' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            [pscustomobject]@{ AppId = @('*'); AccessRight = 'RestrictAccess' }
        }

        Test-MtExoAppRbacCandidate | Should -BeFalse
        $script:Result | Should -Match ([regex]::Escape('| Contoso Mail App | mail-app | Mail.Read |'))
    }

    It 'Fails for full_access_as_app' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'ews-role'; ResourceId = 'exchange-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        Test-MtExoAppRbacCandidate | Should -BeFalse
        $script:Result | Should -Match ([regex]::Escape('| Contoso Mail App | mail-app | full_access_as_app |'))
    }

    It 'Lists the Microsoft Graph and EWS permissions of one app together' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'ews-role'; ResourceId = 'exchange-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        Test-MtExoAppRbacCandidate | Should -BeFalse
        $script:Result | Should -Match ([regex]::Escape('| Contoso Mail App | mail-app | Mail.Read, full_access_as_app |'))
    }

    It 'Passes for <Permission>, which an application access policy cannot restrict' -ForEach @(
        @{ Permission = 'User.Read.All'; RoleId = 'user-read-all-role'; ResourceId = 'graph-sp' }
        @{ Permission = 'MailboxItem.Read.All'; RoleId = 'mailboxitem-read-role'; ResourceId = 'graph-sp' }
        @{ Permission = 'Exchange.ManageAsApp'; RoleId = 'exchange-manage-role'; ResourceId = 'exchange-sp' }
    ) {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = $RoleId; ResourceId = $ResourceId }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        Test-MtExoAppRbacCandidate | Should -BeTrue
    }

    It 'Leaves out a grant MT.1252 reports: <Name>' -ForEach @(
        @{ Name = 'the same permission'; RoleId = 'mail-read-role'; Role = 'Application Mail.Read' }
        @{ Name = 'a broader permission'; RoleId = 'mail-readwrite-role'; Role = 'Application Mail.Read' }
    ) {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = $RoleId; ResourceId = 'graph-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }
        Mock -ModuleName Maester Get-ManagementRoleAssignment {
            [pscustomobject]@{ App = 'app-sp'; Role = $Role; Enabled = $true; CustomResourceScope = 'Sales mailboxes' }
        }

        Test-MtExoAppRbacCandidate | Should -BeTrue
    }

    It 'Keeps the grants a scoped RBAC for Applications assignment does not match' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'mail-send-role'; ResourceId = 'graph-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }
        Mock -ModuleName Maester Get-ManagementRoleAssignment {
            [pscustomobject]@{ App = 'app-sp'; Role = 'Application Mail.Read'; Enabled = $true; CustomResourceScope = 'Sales mailboxes' }
        }

        Test-MtExoAppRbacCandidate | Should -BeFalse
        $script:Result | Should -Match ([regex]::Escape('| Contoso Mail App | mail-app | Mail.Send |'))
    }

    It 'Keeps a grant narrower than the scoped RBAC for Applications permission, which MT.1252 does not report' {
        Mock -ModuleName Maester Get-ManagementRoleAssignment {
            [pscustomobject]@{ App = 'app-sp'; Role = 'Application Mail.ReadWrite'; Enabled = $true; CustomResourceScope = 'Sales mailboxes' }
        }

        Test-MtExoAppRbacCandidate | Should -BeFalse
        $script:Result | Should -Match ([regex]::Escape('| Contoso Mail App | mail-app | Mail.Read |'))
    }

    It 'Keeps a grant when the RBAC for Applications assignment has no resource scope' {
        Mock -ModuleName Maester Get-ManagementRoleAssignment {
            [pscustomobject]@{ App = 'app-sp'; Role = 'Application Mail.Read'; Enabled = $true }
        }

        Test-MtExoAppRbacCandidate | Should -BeFalse
    }

    It 'Keeps full_access_as_app when the app has a scoped Application EWS.AccessAsApp assignment, which MT.1252 does not report' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'ews-role'; ResourceId = 'exchange-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }
        Mock -ModuleName Maester Get-ManagementRoleAssignment {
            [pscustomobject]@{ App = 'app-sp'; Role = 'Application EWS.AccessAsApp'; Enabled = $true; CustomResourceScope = 'Sales mailboxes' }
        }

        Test-MtExoAppRbacCandidate | Should -BeFalse
        $script:Result | Should -Match ([regex]::Escape('| Contoso Mail App | mail-app | full_access_as_app |'))
    }

    It 'Asks for investigation instead of passing when the only finding is an assignment the API does not define' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'unknown-role'; ResourceId = 'graph-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        $returned = Test-MtExoAppRbacCandidate
        $returned | Should -BeNullOrEmpty -Because 'an Investigate result that returns $true is exported to NUnit/JUnit as a pass'
        $script:Investigate | Should -BeTrue
        $script:Result | Should -Not -Match 'Well done'
        $script:Result | Should -Match ([regex]::Escape('| Contoso Mail App | Microsoft Graph | unknown-role |'))
    }

    It 'Lists an assignment the API does not define alongside a failure' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'unknown-role'; ResourceId = 'exchange-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        Test-MtExoAppRbacCandidate | Should -BeFalse
        $script:Investigate | Should -BeFalse -Because 'a definite failure stays a failure'
        $script:Result | Should -Match ([regex]::Escape('| Contoso Mail App | mail-app | Mail.Read |'))
        $script:Result | Should -Match ([regex]::Escape('| Contoso Mail App | Office 365 Exchange Online | unknown-role |'))
    }

    It 'Does not list assignments of apps that no policy limits' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            [pscustomobject]@{ AppId = @('other-app'); AccessRight = 'RestrictAccess' }
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'unknown-role'; ResourceId = 'graph-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        Test-MtExoAppRbacCandidate | Should -BeTrue
        $script:Result | Should -Not -Match 'Not Evaluated'
    }

    It 'Propagates Exchange errors instead of reporting compliance' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy { throw 'Access denied' }

        { Test-MtExoAppRbacCandidate } | Should -Throw '*Access denied*'
    }

    It 'Propagates errors reading RBAC for Applications assignments' {
        Mock -ModuleName Maester Get-ManagementRoleAssignment { throw 'RBAC unavailable' }

        { Test-MtExoAppRbacCandidate } | Should -Throw '*RBAC unavailable*'
    }

    It 'Propagates Graph errors instead of treating unreadable assignments as empty' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } { throw 'Graph unavailable' }

        { Test-MtExoAppRbacCandidate } | Should -Throw '*Graph unavailable*'
    }
}

Describe 'MT.1301 native engine results' {
    BeforeEach {
        Mock -ModuleName Maester Get-MgContext { $null }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            if ($RelativeUri -eq 'servicePrincipals' -and $Filter -eq "appId eq '00000003-0000-0000-c000-000000000000'") {
                [pscustomobject]@{ Id = 'graph-sp'; DisplayName = 'Microsoft Graph'; AppRoles = @([pscustomobject]@{ Id = 'mail-read-role'; Value = 'Mail.Read' }) }
            } elseif ($RelativeUri -eq 'servicePrincipals' -and $Filter) {
                @()
            } elseif ($RelativeUri -eq 'servicePrincipals') {
                [pscustomobject]@{ Id = 'app-sp'; AppId = 'mail-app'; DisplayName = 'Contoso Mail App' }
            } elseif ($RelativeUri -eq 'servicePrincipals/graph-sp/appRoleAssignedTo') {
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'mail-read-role'; ResourceId = 'graph-sp' }
            } else {
                throw "Unexpected Graph request: $RelativeUri"
            }
        }
        Mock -ModuleName Maester Get-ManagementRoleAssignment { @() }
        Mock -ModuleName Maester Get-MtLinkServicePrincipal { 'Contoso Mail App' }
        $script:config = [pscustomobject]@{
            Environment = [pscustomobject]@{
                Services = [pscustomobject]@{ Graph = $true; ExchangeOnline = $true }
                Licenses = @()
            }
        }
    }

    It 'Records <Name> as <Expected> through Invoke-MtTest' -ForEach @(
        @{ Name = 'an app limited only by a RestrictAccess policy'; AccessRight = 'RestrictAccess'; Expected = 'Failed' }
        @{ Name = 'an app with only a DenyAccess policy'; AccessRight = 'DenyAccess'; Expected = 'Passed' }
    ) {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            [pscustomobject]@{ AppId = @('mail-app'); AccessRight = $AccessRight }
        }

        $rows = @(Invoke-MtTest -Id 'MT.1301' -Config $script:config)
        $rows | Should -HaveCount 1
        $rows[0].Result | Should -Be $Expected
        $rows[0].ResultDetail.TestResult | Should -Not -BeNullOrEmpty
    }

    It 'Records an assignment the API does not define as Investigate through Invoke-MtTest' {
        Mock -ModuleName Maester Get-ApplicationAccessPolicy {
            [pscustomobject]@{ AppId = @('mail-app'); AccessRight = 'RestrictAccess' }
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -like 'servicePrincipals/*/appRoleAssignedTo'
        } {
            @(
                [pscustomobject]@{ PrincipalId = 'app-sp'; AppRoleId = 'unknown-role'; ResourceId = 'graph-sp' }
            ) | Where-Object { $RelativeUri -eq "servicePrincipals/$($_.ResourceId)/appRoleAssignedTo" }
        }

        $rows = @(Invoke-MtTest -Id 'MT.1301' -Config $script:config)
        $rows | Should -HaveCount 1
        $rows[0].Result | Should -Be 'Investigate'
    }
}
