Describe 'Test-MtCisTeamsEmailToChannelDisabled (CIS M365 v8.0.0 8.1.2)' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisTeamsEmailToChannelDisabled
        if (-not (Get-Command Get-CsTeamsClientConfiguration -ErrorAction SilentlyContinue)) {
            function global:Get-CsTeamsClientConfiguration { param($Identity) }
            $script:stubbed = $true
        }
    }

    AfterAll {
        if ($script:stubbed) { Remove-Item -Path function:global:Get-CsTeamsClientConfiguration -ErrorAction SilentlyContinue }
    }

    BeforeEach {
        $script:config = [pscustomobject]@{ AllowEmailIntoChannel = $false; RestrictedSenderList = $null }
        Mock -ModuleName Maester Get-CsTeamsClientConfiguration { $script:config }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It 'passes when email into channels is off' {
        Test-MtCisTeamsEmailToChannelDisabled | Should -BeTrue
    }

    It 'passes when email into channels is on and limited to one domain' {
        $script:config = [pscustomobject]@{ AllowEmailIntoChannel = $true; RestrictedSenderList = 'contoso.com' }
        Test-MtCisTeamsEmailToChannelDisabled | Should -BeTrue
    }

    It 'passes when email into channels is on and limited to several domains' {
        $script:config = [pscustomobject]@{ AllowEmailIntoChannel = $true; RestrictedSenderList = 'contoso.com; fabrikam.com' }
        Test-MtCisTeamsEmailToChannelDisabled | Should -BeTrue
    }

    It 'fails when email into channels is on and the domain list holds only separators' {
        $script:config = [pscustomobject]@{ AllowEmailIntoChannel = $true; RestrictedSenderList = ' ; ' }
        Test-MtCisTeamsEmailToChannelDisabled | Should -BeFalse
    }

    It 'fails when email into channels is on without a domain list' {
        $script:config = [pscustomobject]@{ AllowEmailIntoChannel = $true; RestrictedSenderList = $null }
        Test-MtCisTeamsEmailToChannelDisabled | Should -BeFalse
        $script:config = [pscustomobject]@{ AllowEmailIntoChannel = $true; RestrictedSenderList = '' }
        Test-MtCisTeamsEmailToChannelDisabled | Should -BeFalse
    }

    It 'fails channel email limited to a domain with -RequireDisabled (CISA MS.TEAMS.4.1)' {
        $script:config = [pscustomobject]@{ AllowEmailIntoChannel = $true; RestrictedSenderList = 'contoso.com' }
        Test-MtCisTeamsEmailToChannelDisabled -RequireDisabled | Should -BeFalse
    }

    It 'passes email into channels turned off with -RequireDisabled' {
        Test-MtCisTeamsEmailToChannelDisabled -RequireDisabled | Should -BeTrue
    }
}
