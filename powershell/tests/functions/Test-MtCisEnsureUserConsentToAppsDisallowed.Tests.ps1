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

    It 'passes when no user consent policy is assigned' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            Get-Policy @('ManagePermissionGrantsForOwnedResource.DeveloperConsent', 'ManagePermissionGrantsForOwnedResource.microsoft-dynamically-managed-permissions-for-team')
        }

        Test-MtCisEnsureUserConsentToAppsDisallowed | Should -BeTrue
        $script:Result | Should -Match 'Well done'
        $script:Result | Should -Not -Match 'User consent policies assigned'
    }

    It 'passes when no permission grant policy is assigned at all' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { Get-Policy @() }

        Test-MtCisEnsureUserConsentToAppsDisallowed | Should -BeTrue
    }

    It 'fails with <Policy> and names it' -ForEach @(
        @{ Policy = 'microsoft-user-default-legacy' }
        @{ Policy = 'microsoft-user-default-low' }
        @{ Policy = 'microsoft-user-default-recommended' }
        @{ Policy = 'contoso-custom-consent' }
    ) {
        $script:Assigned = @('ManagePermissionGrantsForOwnedResource.DeveloperConsent', "ManagePermissionGrantsForSelf.$Policy")
        Mock -ModuleName Maester Invoke-MtGraphRequest { Get-Policy $script:Assigned }

        Test-MtCisEnsureUserConsentToAppsDisallowed | Should -BeFalse
        $script:Result | Should -BeLike "*| User consent policies assigned | $(Get-MtSafeMarkdown -Text $Policy) |*"
    }

    It 'names every user consent policy that is assigned' {
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            Get-Policy @('ManagePermissionGrantsForSelf.microsoft-user-default-recommended', 'ManagePermissionGrantsForSelf.microsoft-user-default-allow-consent-apps')
        }

        Test-MtCisEnsureUserConsentToAppsDisallowed | Should -BeFalse
        $script:Result | Should -BeLike '*microsoft-user-default-recommended, microsoft-user-default-allow-consent-apps |*'
    }
}
