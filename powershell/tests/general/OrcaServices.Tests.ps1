# ORCA runs a check that needs Defender for Office 365 only when Get-ORCACollection detected it: upstream
# Invoke-ORCA skips it otherwise. The generated tests call Run() themselves, so they skip on the same condition
# instead of running the check on settings that were never read. https://github.com/maester365/maester/issues/2949
BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
    # Exchange Online connected and the licence ORCA.158 names, so only the collection decides.
    $script:config = [pscustomobject]@{
        Environment = [pscustomobject]@{
            Services = [pscustomobject]@{ ExchangeOnline = $true }
            Licenses = @('ATP_ENTERPRISE')
        }
    }
}

Describe 'ORCA checks that need Defender for Office 365' {
    BeforeEach {
        # No real Graph request from the tenant context when the session happens to be connected.
        Mock -ModuleName Maester Get-MgContext { $null }
    }

    It 'skips ORCA.158 when the collection did not detect Defender for Office 365' {
        # EOP only: Get-ORCACollection found no Get-AtpPolicyForO365, so it read no AtpPolicy.
        Mock -ModuleName Maester Get-MtOrcaCollection { @{ Services = 1 } }

        $rows = @(Invoke-MtTest -Id 'ORCA.158' -Config $script:config)
        $rows | Should -HaveCount 1
        $rows[0].Result | Should -Be 'Skipped'
        $rows[0].ResultDetail.SkippedReason | Should -Match 'Get-AtpPolicyForO365 is not available'
    }

    It 'runs ORCA.158 and records <Expected> when Defender for Office 365 was detected and the setting is <Enabled>' -ForEach @(
        @{ Enabled = $true; Expected = 'Passed' }
        @{ Enabled = $false; Expected = 'Failed' }
    ) {
        # EOP and MDO, with the policy the check reads.
        Mock -ModuleName Maester Get-MtOrcaCollection {
            @{ Services = 3; AtpPolicy = [pscustomobject]@{ Name = 'Default'; EnableATPForSPOTeamsODB = $Enabled } }
        }

        $rows = @(Invoke-MtTest -Id 'ORCA.158' -Config $script:config)
        $rows | Should -HaveCount 1
        $rows[0].Result | Should -Be $Expected
    }
}
