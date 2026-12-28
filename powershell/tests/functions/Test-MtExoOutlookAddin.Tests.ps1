BeforeAll {
    $testRoot = Resolve-Path (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', '..')
    . (Join-Path -Path $testRoot -ChildPath 'tests' -AdditionalChildPath 'maester', 'exchange', 'Test.MT.1041.ps1')
}

Describe 'MT.1041 Outlook add-in roles in the default role assignment policy' {
    BeforeAll {
        function New-Policy ($Name, $IsDefault, $AssignedRoles) {
            [pscustomobject]@{ Identity = $Name; Name = $Name; IsDefault = $IsDefault; AssignedRoles = $AssignedRoles }
        }
        $addInRoles = 'My Custom Apps', 'My Marketplace Apps', 'My ReadWriteMailbox Apps'
    }

    BeforeEach {
        Mock Add-MtTestResultDetail {}
        $script:policies = @()
        Mock Get-MtExo {
            if ($Request -eq 'RoleAssignmentPolicy') { return $script:policies }
            foreach ($policy in $script:policies) {
                foreach ($role in $policy.AssignedRoles) { [pscustomobject]@{ Role = $role; RoleAssigneeName = $policy.Name } }
            }
        }
    }

    It 'fails when the default policy has the add-in roles' {
        $script:policies = @(New-Policy -Name 'Default Role Assignment Policy' -IsDefault $true -AssignedRoles (@('MyBaseOptions') + $addInRoles))
        Test-MtExoOutlookAddin | Should -BeFalse
    }

    It 'passes when the default policy has no add-in roles' {
        $script:policies = @(New-Policy -Name 'Default Role Assignment Policy' -IsDefault $true -AssignedRoles @('MyBaseOptions'))
        Test-MtExoOutlookAddin | Should -BeTrue
    }

    It 'fails when only <Role> is assigned' -ForEach @(
        @{ Role = 'My Custom Apps' }
        @{ Role = 'My Marketplace Apps' }
        @{ Role = 'My ReadWriteMailbox Apps' }
    ) {
        $script:policies = @(New-Policy -Name 'Default Role Assignment Policy' -IsDefault $true -AssignedRoles @('MyBaseOptions', $Role))
        Test-MtExoOutlookAddin | Should -BeFalse
    }

    It 'fails when the default policy was renamed and has the add-in roles' {
        $script:policies = @(New-Policy -Name 'Contoso Policy' -IsDefault $true -AssignedRoles (@('MyBaseOptions') + $addInRoles))
        Test-MtExoOutlookAddin | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -match 'Contoso Policy' }
    }

    It 'fails when another policy is the default and has the add-in roles' {
        $script:policies = @(
            New-Policy -Name 'Default Role Assignment Policy' -IsDefault $false -AssignedRoles @('MyBaseOptions')
            New-Policy -Name 'Contoso Policy' -IsDefault $true -AssignedRoles (@('MyBaseOptions') + $addInRoles)
        )
        Test-MtExoOutlookAddin | Should -BeFalse
    }

    It 'escapes the policy name in the result' {
        $script:policies = @(New-Policy -Name '[Contoso](https://example.com)' -IsDefault $true -AssignedRoles (@('MyBaseOptions') + $addInRoles))
        Test-MtExoOutlookAddin | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -notmatch '\[Contoso\]\(https://example' }
    }

    It 'does not pass when no default policy is returned' {
        Test-MtExoOutlookAddin | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -Times 1 -Exactly -ParameterFilter { $Result -match 'was not returned' }
    }
}
