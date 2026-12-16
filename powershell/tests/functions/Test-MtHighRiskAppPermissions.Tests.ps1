Describe 'Test-MtHighRiskAppPermissions' {
    BeforeAll {
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtHighRiskAppPermissions

        # PrivilegedAccess.ReadWrite.AzureADGroup: a direct path, as an application permission (by id) and as a
        # delegated permission (by name).
        $script:directAppRoleId = '2f6817f8-7b12-4f0f-bc18-eeaf60705a9e'
        $script:directScope = 'PrivilegedAccess.ReadWrite.AzureADGroup'

        function Get-TestServicePrincipal {
            param([string] $Id, [string] $Name)

            return [pscustomobject]@{ id = $Id; appId = "app-$Id"; appDisplayName = $Name }
        }
    }

    BeforeEach {
        $script:testResultMarkdown = $null
        $script:graphRequests = [System.Collections.Generic.List[object]]::new()
        $script:servicePrincipals = @()
        $script:appRoleAssignments = @()
        $script:permissionGrants = @()

        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result)

            $script:testResultMarkdown = $Result
        }

        # Answers as Invoke-MtGraphRequest does: one flat list for all the requests it was given.
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            $script:graphRequests.Add(@($RelativeUri))
            if ($RelativeUri.Count -eq 1 -and $RelativeUri[0] -eq 'servicePrincipals') { return $script:servicePrincipals }
            if ($RelativeUri[0] -like '*/appRoleAssignments') { return $script:appRoleAssignments }
            if ($RelativeUri[0] -like '*/oauth2PermissionGrants') { return $script:permissionGrants }
            throw "Unexpected Graph request: $($RelativeUri -join ', ')"
        }
    }

    It 'asks for all service principals in two requests, not two for each service principal' {
        $script:servicePrincipals = 1..45 | ForEach-Object { Get-TestServicePrincipal -Id "sp-$_" -Name "App $_" }

        Test-MtHighRiskAppPermissions -AttackPath Direct | Should -BeTrue

        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 3 -Exactly
        $script:graphRequests[1].Count | Should -Be 45
        $script:graphRequests[1][0] | Should -Be 'servicePrincipals/sp-1/appRoleAssignments'
        $script:graphRequests[2].Count | Should -Be 45
        $script:graphRequests[2][44] | Should -Be 'servicePrincipals/sp-45/oauth2PermissionGrants'
    }

    It 'passes when no service principal holds a critical permission' {
        $script:servicePrincipals = @(Get-TestServicePrincipal -Id 'sp-1' -Name 'Harmless app')
        $script:appRoleAssignments = @([pscustomobject]@{ principalId = 'sp-1'; appRoleId = '00000000-0000-0000-0000-000000000001' })
        $script:permissionGrants = @([pscustomobject]@{ clientId = 'sp-1'; scope = 'User.Read openid' })

        Test-MtHighRiskAppPermissions -AttackPath Direct | Should -BeTrue
        $script:testResultMarkdown | Should -Match '^Well done'
    }

    It 'reports an application permission on the service principal it is assigned to' {
        $script:servicePrincipals = @(
            Get-TestServicePrincipal -Id 'sp-1' -Name 'Harmless app'
            Get-TestServicePrincipal -Id 'sp-2' -Name 'Risky app'
        )
        $script:appRoleAssignments = @(
            [pscustomobject]@{ principalId = 'sp-1'; appRoleId = '00000000-0000-0000-0000-000000000001' }
            [pscustomobject]@{ principalId = 'sp-2'; appRoleId = $script:directAppRoleId }
        )

        Test-MtHighRiskAppPermissions -AttackPath Direct | Should -BeFalse
        $script:testResultMarkdown | Should -Match '\[Risky app\]\(.*objectId/sp-2/appId/app-sp-2\) \| app-sp-2 \| PrivilegedAccess\.ReadWrite\.AzureADGroup \| Application \| Direct'
        $script:testResultMarkdown | Should -Not -Match 'Harmless app'
    }

    It 'reports a delegated permission on its client, for every scope in the grant' {
        $script:servicePrincipals = @(
            Get-TestServicePrincipal -Id 'sp-1' -Name 'Risky app'
            Get-TestServicePrincipal -Id 'sp-2' -Name 'Harmless app'
        )
        $script:permissionGrants = @(
            [pscustomobject]@{ clientId = 'sp-1'; scope = "User.Read $($script:directScope)" }
            [pscustomobject]@{ clientId = 'sp-2'; scope = 'User.Read' }
        )

        Test-MtHighRiskAppPermissions -AttackPath Direct | Should -BeFalse
        $script:testResultMarkdown | Should -Match '\[Risky app\]\(.*\) \| app-sp-1 \| PrivilegedAccess\.ReadWrite\.AzureADGroup \| Delegated \| Direct'
        $script:testResultMarkdown | Should -Not -Match 'Harmless app'
    }

    It 'keeps the order of the service principals in the result' {
        $script:servicePrincipals = @(
            Get-TestServicePrincipal -Id 'sp-1' -Name 'First app'
            Get-TestServicePrincipal -Id 'sp-2' -Name 'Second app'
        )
        # Graph answers a batch in any order.
        $script:appRoleAssignments = @(
            [pscustomobject]@{ principalId = 'sp-2'; appRoleId = $script:directAppRoleId }
            [pscustomobject]@{ principalId = 'sp-1'; appRoleId = $script:directAppRoleId }
        )

        Test-MtHighRiskAppPermissions -AttackPath Direct | Should -BeFalse
        $script:testResultMarkdown.IndexOf('First app') | Should -BeLessThan $script:testResultMarkdown.IndexOf('Second app')
    }

    It 'does not count a direct permission as an indirect path' {
        $script:servicePrincipals = @(Get-TestServicePrincipal -Id 'sp-1' -Name 'Risky app')
        $script:appRoleAssignments = @([pscustomobject]@{ principalId = 'sp-1'; appRoleId = $script:directAppRoleId })

        Test-MtHighRiskAppPermissions -AttackPath Indirect | Should -BeTrue
    }

    It 'leaves out a service principal without an id and a grant without a scope' {
        $script:servicePrincipals = @(
            Get-TestServicePrincipal -Id '' -Name 'No id'
            Get-TestServicePrincipal -Id 'sp-1' -Name 'Harmless app'
        )
        $script:permissionGrants = @([pscustomobject]@{ clientId = 'sp-1'; scope = $null })

        Test-MtHighRiskAppPermissions -AttackPath Direct | Should -BeTrue
        $script:graphRequests[1] | Should -Be @('servicePrincipals/sp-1/appRoleAssignments')
    }

    It 'asks for nothing more when the tenant has no service principals' {
        Test-MtHighRiskAppPermissions -AttackPath Direct | Should -BeTrue

        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 1 -Exactly
    }
}
