BeforeAll {
    Import-Module $PSScriptRoot/../../Maester.psd1 -Force
}

Describe 'Test-MtCisSafeAntiPhishingPolicy preset policies' -Tag 'Unit' {
    BeforeEach {
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It 'passes when the Standard preset policy is scoped by an enabled EOP preset rule and has no custom rule' {
        $policy = [pscustomobject]@{
            Name                                = 'Standard Preset Security Policy'
            Identity                            = 'Standard Preset Security Policy'
            RecommendedPolicyType               = 'Standard'
            Enabled                             = $true
            PhishThresholdLevel                 = 3
            EnableTargetedUserProtection        = $true
            TargetedUsersToProtect              = @('CEO;ceo@contoso.com')
            EnableOrganizationDomainsProtection = $true
            EnableMailboxIntelligence           = $true
            EnableMailboxIntelligenceProtection = $true
            EnableSpoofIntelligence             = $true
            TargetedUserProtectionAction        = 'Quarantine'
            TargetedDomainProtectionAction      = 'Quarantine'
            MailboxIntelligenceProtectionAction = 'Quarantine'
            EnableFirstContactSafetyTips        = $true
            EnableSimilarUsersSafetyTips        = $true
            EnableSimilarDomainsSafetyTips      = $true
            EnableUnusualCharactersSafetyTips   = $true
            HonorDmarcPolicy                    = $true
        }
        $presetRule = [pscustomobject]@{ Identity = 'Standard Preset Security Policy'; State = 'Enabled' }
        Mock -ModuleName Maester Get-MtExo {
            param($Request)
            switch ($Request) {
                'AntiPhishPolicy' { $policy }
                'AntiPhishRule' { @() }
                'EOPProtectionPolicyRule' { $presetRule }
                'AcceptedDomain' { [pscustomobject]@{ Name = 'contoso.com' } }
            }
        }.GetNewClosure()

        InModuleScope Maester {
            Test-MtCisSafeAntiPhishingPolicy | Should -BeTrue
        }
    }

    It 'fails when the preset policy has no enabled EOP preset rule' {
        $policy = [pscustomobject]@{
            Name = 'Standard Preset Security Policy'; Identity = 'Standard Preset Security Policy'; RecommendedPolicyType = 'Standard'
            Enabled = $true; PhishThresholdLevel = 3
        }
        Mock -ModuleName Maester Get-MtExo {
            param($Request)
            switch ($Request) {
                'AntiPhishPolicy' { $policy }
                'AntiPhishRule' { @() }
                'EOPProtectionPolicyRule' { [pscustomobject]@{ Identity = 'Standard Preset Security Policy'; State = 'Disabled' } }
                'AcceptedDomain' { [pscustomobject]@{ Name = 'contoso.com' } }
            }
        }.GetNewClosure()

        InModuleScope Maester {
            Test-MtCisSafeAntiPhishingPolicy | Should -BeFalse
        }
    }
}
