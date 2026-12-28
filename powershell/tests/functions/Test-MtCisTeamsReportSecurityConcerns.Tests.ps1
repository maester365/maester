Describe 'Test-MtCisTeamsReportSecurityConcerns (CIS M365 v8.0.0 8.6.1)' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisTeamsReportSecurityConcerns
        $script:stubs = @()
        foreach ($name in @('Get-CsTeamsMessagingPolicy')) {
            if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
                Set-Item -Path "function:global:$name" -Value { param($Identity) }
                $script:stubs += $name
            }
        }
    }

    AfterAll {
        foreach ($name in $script:stubs) { Remove-Item -Path "function:global:$name" -ErrorAction SilentlyContinue }
    }

    BeforeEach {
        $script:teams = [pscustomobject]@{ AllowSecurityEndUserReporting = $true }
        $script:report = [pscustomobject]@{
            ReportChatMessageEnabled                    = $false
            ReportChatMessageToCustomizedAddressEnabled = $true
            ReportChatMessageAddresses                  = @('soc@contoso.com')
            ReportJunkAddresses                         = @()
            ReportNotJunkAddresses                      = @()
            ReportPhishAddresses                        = @()
        }
        Mock -ModuleName Maester Get-CsTeamsMessagingPolicy { $script:teams }
        Mock -ModuleName Maester Get-MtExo -ParameterFilter { $Request -eq 'ReportSubmissionPolicy' } { $script:report }
        $script:Result = $null
        Mock -ModuleName Maester Add-MtTestResultDetail { param($Result) $script:Result = $Result }
    }

    It 'passes when Teams reports go only to the reporting mailbox, without Outlook reporting addresses' {
        Test-MtCisTeamsReportSecurityConcerns | Should -BeTrue
    }

    It 'fails when no reporting mailbox is set for Teams' {
        $script:report.ReportChatMessageAddresses = @()
        Test-MtCisTeamsReportSecurityConcerns | Should -BeFalse
    }

    It 'fails when reported Teams items also go to Microsoft' {
        $script:report.ReportChatMessageEnabled = $true
        Test-MtCisTeamsReportSecurityConcerns | Should -BeFalse
    }

    It 'fails when reported Teams items do not go to the reporting mailbox' {
        $script:report.ReportChatMessageToCustomizedAddressEnabled = $false
        Test-MtCisTeamsReportSecurityConcerns | Should -BeFalse
    }

    It 'fails when users cannot report security concerns in Teams' {
        $script:teams.AllowSecurityEndUserReporting = $false
        Test-MtCisTeamsReportSecurityConcerns | Should -BeFalse
    }

    It 'fails when Teams reporting is not set' {
        $script:teams = [pscustomobject]@{ AllowSecurityEndUserReporting = $null }
        Test-MtCisTeamsReportSecurityConcerns | Should -BeFalse
    }

    It 'escapes tenant-controlled Markdown in the reporting mailbox' {
        $destination = 'triage@contoso.com|[link](https://example.com)'
        $script:report.ReportChatMessageAddresses = @($destination)

        Test-MtCisTeamsReportSecurityConcerns | Should -BeTrue
        $safeDestination = Get-MtSafeMarkdown -Text $destination
        $script:Result | Should -Match ([regex]::Escape("| ReportChatMessageAddresses | $safeDestination |"))
    }

    It 'fails when no report submission policy is returned' {
        $script:report = $null
        Test-MtCisTeamsReportSecurityConcerns | Should -BeFalse
        $script:Result | Should -Match 'No report submission policy was returned'
    }

    It 'fails when ReportChatMessageEnabled is not returned' {
        $script:report.ReportChatMessageEnabled = $null
        Test-MtCisTeamsReportSecurityConcerns | Should -BeFalse
    }

    It 'fails when ReportChatMessageToCustomizedAddressEnabled is not returned' {
        $script:report.ReportChatMessageToCustomizedAddressEnabled = $null
        Test-MtCisTeamsReportSecurityConcerns | Should -BeFalse
    }

    It 'fails when the only reporting mailbox is blank' {
        $script:report.ReportChatMessageAddresses = @('  ')
        Test-MtCisTeamsReportSecurityConcerns | Should -BeFalse
    }
}
