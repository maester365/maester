BeforeAll {
    Import-Module $PSScriptRoot/../../Maester.psd1 -Force
}

Describe 'Test-MtCisSafeLink' -Tag 'Unit' {
    BeforeEach {
        Mock -ModuleName Maester Add-MtTestResultDetail { }
        $script:goodPolicy = [ordered]@{
            EnableSafeLinksForEmail  = $true
            EnableSafeLinksForTeams  = $true
            EnableSafeLinksForOffice = $true
            TrackClicks              = $true
            AllowClickThrough        = $false
            ScanUrls                 = $true
            EnableForInternalSenders = $true
            DeliverMessageAfterScan  = $true
            DisableUrlRewrite        = $false
        }
        $script:policies = @(
            [pscustomobject]($script:goodPolicy + @{ Name = 'Standard Preset Security Policy'; RecommendedPolicyType = 'Standard' })
            [pscustomobject]($script:goodPolicy + @{ Name = 'Strict Preset Security Policy'; RecommendedPolicyType = 'Strict' })
        )
        $script:presetRules = @(
            [pscustomobject]@{ Identity = 'Standard Preset Security Policy'; State = 'Enabled' }
            [pscustomobject]@{ Identity = 'Strict Preset Security Policy'; State = 'Disabled' }
        )
    }

    It 'passes when protection comes from an enabled Standard preset policy and no custom rule exists' {
        $policies = $script:policies
        $presetRules = $script:presetRules
        Mock -ModuleName Maester Get-MtExo {
            param($Request)
            switch ($Request) {
                'SafeLinksPolicy' { $policies }
                'ATPProtectionPolicyRule' { $presetRules }
                'SafeLinksRule' { @() }
            }
        }.GetNewClosure()

        InModuleScope Maester {
            Test-MtCisSafeLink | Should -BeTrue
        }
    }

    It 'fails when the enabled preset policy has a setting that does not match CIS' {
        $policies = @(
            [pscustomobject]($script:goodPolicy + @{ Name = 'Standard Preset Security Policy'; RecommendedPolicyType = 'Standard' } | ForEach-Object { $_['AllowClickThrough'] = $true; $_ })
        )
        $presetRules = $script:presetRules
        Mock -ModuleName Maester Get-MtExo {
            param($Request)
            switch ($Request) {
                'SafeLinksPolicy' { $policies }
                'ATPProtectionPolicyRule' { $presetRules }
                'SafeLinksRule' { @() }
            }
        }.GetNewClosure()

        InModuleScope Maester {
            Test-MtCisSafeLink | Should -BeFalse
        }
    }

    It 'falls back to the priority 0 custom rule when no preset rule is enabled' {
        $custom = [pscustomobject]($script:goodPolicy + @{ Name = 'Custom'; RecommendedPolicyType = 'Custom' })
        Mock -ModuleName Maester Get-MtExo {
            param($Request)
            switch ($Request) {
                'SafeLinksPolicy' { $custom }
                'ATPProtectionPolicyRule' { @([pscustomobject]@{ Identity = 'Standard Preset Security Policy'; State = 'Disabled' }) }
                'SafeLinksRule' { [pscustomobject]@{ Name = 'Custom'; Priority = '0'; State = 'Enabled'; SafeLinksPolicy = 'Custom' } }
            }
        }.GetNewClosure()

        InModuleScope Maester {
            Test-MtCisSafeLink | Should -BeTrue
        }
    }
}
