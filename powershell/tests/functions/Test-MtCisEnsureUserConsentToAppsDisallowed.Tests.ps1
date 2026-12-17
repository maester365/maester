Describe 'Test-MtCisEnsureUserConsentToAppsDisallowed' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisEnsureUserConsentToAppsDisallowed

        function Get-Policy {
            param([string[]] $Assigned)
            [pscustomobject]@{ defaultUserRolePermissions = [pscustomobject]@{ permissionGrantPoliciesAssigned = $Assigned } }
        }
    }

    BeforeEach {
        $script:Result = $null
        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result)
            $script:Result = $Result
        }
    }

    It 'returns the result of CISA.MS.AAD.5.2 (<Expected>)' -ForEach @(
        @{ Expected = $true }
        @{ Expected = $false }
    ) {
        $script:Expected = $Expected
        Mock -ModuleName Maester Test-MtCisaAppUserConsent { $script:Expected }

        Test-MtCisEnsureUserConsentToAppsDisallowed | Should -Be $Expected
        Should -Invoke Test-MtCisaAppUserConsent -ModuleName Maester -Times 1 -Exactly
    }

    It 'fails with microsoft-user-default-recommended, the policy behind Let Microsoft manage your consent settings, and names it' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            Get-Policy @('ManagePermissionGrantsForOwnedResource.microsoft-dynamically-managed-permissions-for-team', 'ManagePermissionGrantsForSelf.microsoft-user-default-recommended')
        }

        Test-MtCisEnsureUserConsentToAppsDisallowed | Should -BeFalse
        $script:Result | Should -BeLike '*| User consent policies assigned | microsoft-user-default-recommended |*'
    }

    It 'passes when only owner consent policies are assigned' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            Get-Policy @('ManagePermissionGrantsForOwnedResource.DeveloperConsent', 'ManagePermissionGrantsForOwnedResource.microsoft-dynamically-managed-permissions-for-team')
        }

        Test-MtCisEnsureUserConsentToAppsDisallowed | Should -BeTrue
        $script:Result | Should -Match 'Well done'
    }
}
