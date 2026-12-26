BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    Use-MtModuleFunction -Name Test-MtCisPerUserMfaDisabled, Test-MtCisEntraAdminCenterRestricted, Test-MtCisKeepMeSignedInHidden
}

Describe 'Test-MtCisPerUserMfaDisabled (CIS M365 v8.0.0 5.1.2.1)' {
    BeforeEach {
        $script:Result = $null
        $script:Skipped = $null
        Mock -ModuleName Maester Add-MtTestResultDetail { param($Result, $SkippedBecause) $script:Result = $Result; $script:Skipped = $SkippedBecause }
        $script:users = @(
            [pscustomobject]@{ id = 'fa4efa4e-0000-0000-0000-000000000001'; displayName = 'Adele'; userPrincipalName = 'adele@contoso.com'; perUserMfaState = 'disabled' }
            [pscustomobject]@{ id = 'fa4efa4e-0000-0000-0000-000000000002'; displayName = 'Ben | [x](https://example.invalid)'; userPrincipalName = 'ben@contoso.com'; perUserMfaState = 'disabled' }
        )
        Mock -ModuleName Maester Invoke-MtGraphRequest { $script:users }
    }

    It 'passes when per-user MFA is disabled for every user' {
        Test-MtCisPerUserMfaDisabled | Should -BeTrue
    }

    It 'fails and lists a user with per-user MFA <State>' -ForEach @(@{ State = 'enabled' }, @{ State = 'enforced' }) {
        $script:users[1].perUserMfaState = $State
        Test-MtCisPerUserMfaDisabled | Should -BeFalse
        $script:Result | Should -Match "\| $State \|"
        $script:Result | Should -Not -Match '\]\(https'
    }

    It 'asks for investigation when some users have no or an unknown state' {
        $script:Investigate = $null
        Mock -ModuleName Maester Add-MtTestResultDetail { param($Result, $SkippedBecause, [switch] $Investigate) $script:Investigate = [bool]$Investigate }
        $script:users[1].perUserMfaState = 'unknownFutureValue'
        Test-MtCisPerUserMfaDisabled | Should -BeTrue
        $script:Investigate | Should -BeTrue
    }

    It 'is skipped when Graph does not return perUserMfaState' {
        $script:users | ForEach-Object { $_.perUserMfaState = $null }
        Test-MtCisPerUserMfaDisabled | Should -BeNullOrEmpty
        $script:Skipped | Should -Be 'Custom'
    }
}

Describe 'Test-MtCisEntraAdminCenterRestricted (CIS M365 v8.0.0 5.1.2.4)' {
    BeforeEach {
        $script:Skipped = $null
        Mock -ModuleName Maester Add-MtTestResultDetail { param($Result, $SkippedBecause) $script:Skipped = $SkippedBecause }
    }

    It 'passes when restrictNonAdminAccess is true' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { [pscustomobject]@{ restrictNonAdminAccess = $true } }
        Test-MtCisEntraAdminCenterRestricted | Should -BeTrue
    }

    It 'fails when restrictNonAdminAccess is false' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { [pscustomobject]@{ restrictNonAdminAccess = $false } }
        Test-MtCisEntraAdminCenterRestricted | Should -BeFalse
    }

    It 'fails when the setting was never changed (404)' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Response status code does not indicate success: NotFound (Not Found).' }
        Test-MtCisEntraAdminCenterRestricted | Should -BeFalse
    }

    It 'is skipped when the session may not read the setting (403)' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Response status code does not indicate success: Forbidden (Forbidden).' }
        Test-MtCisEntraAdminCenterRestricted | Should -BeNullOrEmpty
        $script:Skipped | Should -Be 'NotAuthorized'
    }

    It 'throws on another error, even when its request id contains 404 or 403' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Response status code does not indicate success: ServiceUnavailable (Service Unavailable). request-id: a1b2404c-0000-4000-8000-000000000403' }
        { Test-MtCisEntraAdminCenterRestricted } | Should -Throw
    }
}

Describe 'Test-MtCisKeepMeSignedInHidden (CIS M365 v8.0.0 5.1.2.5)' {
    BeforeEach {
        Mock -ModuleName Maester Add-MtTestResultDetail { }
        $script:branding = [pscustomobject]@{ isKeepMeSignedInDisabled = $true }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -eq 'organization' } { [pscustomobject]@{ id = 'fa4efa4e-0000-0000-0000-000000000010' } }
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -like 'organization/*/branding' } { $script:branding }
    }

    It 'passes when the option to stay signed in is hidden' {
        Test-MtCisKeepMeSignedInHidden | Should -BeTrue
    }

    It 'fails when the option to stay signed in is shown' {
        $script:branding.isKeepMeSignedInDisabled = $false
        Test-MtCisKeepMeSignedInHidden | Should -BeFalse
    }

    It 'fails when the tenant has no default branding (404)' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -like 'organization/*/branding' } { throw 'Response status code does not indicate success: NotFound (Not Found).' }
        Test-MtCisKeepMeSignedInHidden | Should -BeFalse
    }

    It 'throws on another error, even when its request id contains 404' {
        Mock -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter { $RelativeUri -like 'organization/*/branding' } { throw 'Response status code does not indicate success: ServiceUnavailable (Service Unavailable). request-id: a1b2404c-0000-4000-8000-000000000001' }
        { Test-MtCisKeepMeSignedInHidden } | Should -Throw
    }

    It 'is skipped when the branding does not return isKeepMeSignedInDisabled' {
        $script:branding = [pscustomobject]@{ id = '0' }
        Test-MtCisKeepMeSignedInHidden | Should -BeNullOrEmpty
    }
}
