# A pack or custom test written against an older Maester runs a renamed built-in test by its previous ID.
BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
    # Nothing connected, so the test is skipped and makes no request.
    $script:config = [pscustomobject]@{ Environment = [pscustomobject]@{ Services = [pscustomobject]@{} } }
}

Describe 'Invoke-MtTest with the previous ID of a renamed test' {
    BeforeEach {
        Mock -ModuleName Maester Get-MgContext { $null }
    }

    It 'runs the test under its current ID when a maintainer recorded the rename' {
        $rows = @(Invoke-MtTest -Id 'CISA.MS.EXO.10.2' -Config $script:config -ErrorVariable errors -ErrorAction SilentlyContinue)
        $errors | Should -HaveCount 0
        $rows | Should -HaveCount 1
        $rows[0].Id | Should -Be 'CISA.MS.SECURITYSUITE.1.3'
        # Selected and gated by its service, not left out of the plan as not selected.
        $rows[0].Result | Should -Be 'Skipped'
        $rows[0].ResultDetail.SkippedReason | Should -Not -Match 'not selected'
    }

    It 'runs the renamed test beside a current ID in the same call' {
        $rows = @(Invoke-MtTest -Id 'MT.1005', 'CISA.MS.EXO.10.2' -Config $script:config -ErrorVariable errors -ErrorAction SilentlyContinue)
        $errors | Should -HaveCount 0
        $renamed = @($rows | Where-Object Id -EQ 'CISA.MS.SECURITYSUITE.1.3')
        $renamed | Should -HaveCount 1
        $renamed[0].Result | Should -Be 'Skipped'
        $renamed[0].ResultDetail.SkippedReason | Should -Not -Match 'not selected'
    }

    It 'returns nothing for a retired test' {
        InModuleScope Maester { Resolve-MtLegacyTestId -Id 'MT.1185' } | Should -BeNullOrEmpty
    }

    It 'follows a known prefix rename' {
        InModuleScope Maester { Resolve-MtLegacyTestId -Id 'MS.AAD.1.1' } | Should -Be 'CISA.MS.AAD.1.1'
    }

    It 'does not follow a match made only from a title' {
        InModuleScope Maester { Resolve-MtLegacyTestId -Id 'ORCA120' } | Should -BeNullOrEmpty
    }

    It 'does not map a wildcard pattern' {
        InModuleScope Maester { Resolve-MtLegacyTestId -Id 'CISA.MS.EXO.10.*' } | Should -BeNullOrEmpty
    }

    It 'still reports an ID that no test has had' {
        $null = Invoke-MtTest -Id 'CONTOSO.NOPE.1' -Config $script:config -ErrorVariable errors -ErrorAction SilentlyContinue
        "$errors" | Should -Match 'No native test matches: CONTOSO.NOPE.1'
    }
}
