BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    Use-MtModuleFunction -Name Test-MtCisStrictPresetForPriorityAccount

    function Get-StrictRuleFixture {
        param([hashtable] $Conditions = @{})
        $rule = [ordered]@{
            Identity                  = 'Strict Preset Security Policy'
            State                     = 'Enabled'
            SentTo                    = $null
            SentToMemberOf            = $null
            RecipientDomainIs         = $null
            ExceptIfSentTo            = $null
            ExceptIfSentToMemberOf    = $null
            ExceptIfRecipientDomainIs = $null
        }
        foreach ($key in $Conditions.Keys) { $rule[$key] = $Conditions[$key] }
        [pscustomobject]$rule
    }
}

Describe 'Test-MtCisStrictPresetForPriorityAccount (CIS M365 v8.0.0 2.4.2)' {
    BeforeEach {
        $script:Result = $null
        $script:Investigate = $null
        $script:EopRule = Get-StrictRuleFixture
        $script:AtpRule = Get-StrictRuleFixture
        $script:Vips = @([pscustomobject]@{ DisplayName = 'Chief Executive'; UserPrincipalName = 'ceo@contoso.com'; WindowsEmailAddress = 'ceo@contoso.com'; Name = 'ceo' })
        $script:AntiPhish = [pscustomobject]@{ RecommendedPolicyType = 'Strict'; EnableTargetedUserProtection = $true; TargetedUsersToProtect = @('Chief Executive;ceo@contoso.com'); ExcludedSenders = @(); ExcludedDomains = @() }
        Mock -ModuleName Maester Add-MtTestResultDetail { param($Result, [switch] $Investigate) $script:Result = $Result; $script:Investigate = [bool]$Investigate }
        Mock -ModuleName Maester Get-MtExo {
            switch ($Request) {
                'EOPProtectionPolicyRule' { $script:EopRule }
                'ATPProtectionPolicyRule' { $script:AtpRule }
                'AntiPhishPolicy' { $script:AntiPhish }
                'VipUser' { $script:Vips }
            }
        }
    }

    It 'passes when both rules apply to all recipients and the priority account is a protected custom user' {
        Test-MtCisStrictPresetForPriorityAccount | Should -BeTrue
        $script:Investigate | Should -BeFalse
        $script:Result | Should -Match 'All recipients'
    }

    It 'passes when a SentTo or RecipientDomainIs condition includes the priority account' {
        $script:EopRule = Get-StrictRuleFixture -Conditions @{ SentTo = @('CEO@contoso.com') }
        $script:AtpRule = Get-StrictRuleFixture -Conditions @{ RecipientDomainIs = @('contoso.com') }
        Test-MtCisStrictPresetForPriorityAccount | Should -BeTrue
        $script:Investigate | Should -BeFalse
    }

    It 'fails when a condition leaves out the priority account' {
        $script:AtpRule = Get-StrictRuleFixture -Conditions @{ SentTo = @('someone@contoso.com') }
        Test-MtCisStrictPresetForPriorityAccount | Should -BeFalse
        $script:Result | Should -Match 'Chief Executive not covered'
    }

    It 'fails when SentTo and RecipientDomainIs combine with AND and the domain does not match' {
        $script:EopRule = Get-StrictRuleFixture -Conditions @{ SentTo = @('ceo@contoso.com'); RecipientDomainIs = @('fabrikam.com') }
        Test-MtCisStrictPresetForPriorityAccount | Should -BeFalse
    }

    It 'fails when an exception excludes the priority account' {
        $script:EopRule = Get-StrictRuleFixture -Conditions @{ ExceptIfSentTo = @('ceo@contoso.com') }
        Test-MtCisStrictPresetForPriorityAccount | Should -BeFalse
    }

    It 'asks for investigation when the rule targets a group' {
        $script:AtpRule = Get-StrictRuleFixture -Conditions @{ SentToMemberOf = @('Priority Accounts') }
        Test-MtCisStrictPresetForPriorityAccount | Should -BeTrue
        $script:Investigate | Should -BeTrue
    }

    It 'asks for investigation when trusted senders are set on the Strict anti-phishing policy' {
        $script:AntiPhish.ExcludedDomains = @('partner.example')
        Test-MtCisStrictPresetForPriorityAccount | Should -BeTrue
        $script:Investigate | Should -BeTrue
        $script:Result | Should -Match 'partner\.example'
    }

    It 'fails when the priority account is not a protected custom user' {
        $script:AntiPhish.TargetedUsersToProtect = @()
        Test-MtCisStrictPresetForPriorityAccount | Should -BeFalse
        $script:Result | Should -Match 'Not in protected custom users\\?: Chief Executive'
    }

    It 'asks for investigation when no priority account is tagged' {
        $script:Vips = @()
        Test-MtCisStrictPresetForPriorityAccount | Should -BeTrue
        $script:Investigate | Should -BeTrue
        $script:Result | Should -Match 'no priority accounts are tagged'
    }

    It 'fails when a rule is not returned' {
        $script:EopRule = $null
        Test-MtCisStrictPresetForPriorityAccount | Should -BeFalse
        $script:Result | Should -Match 'Not found'
    }

    It 'fails when a rule is disabled' {
        $script:AtpRule = Get-StrictRuleFixture -Conditions @{ State = 'Disabled' }
        Test-MtCisStrictPresetForPriorityAccount | Should -BeFalse
    }

    It 'fails when a domain exception excludes the priority account' {
        $script:AtpRule = Get-StrictRuleFixture -Conditions @{ ExceptIfRecipientDomainIs = @('contoso.com') }
        Test-MtCisStrictPresetForPriorityAccount | Should -BeFalse
    }

    It 'asks for investigation when a group exception may exclude the priority account' {
        $script:EopRule = Get-StrictRuleFixture -Conditions @{ ExceptIfSentToMemberOf = @('Contractors') }
        Test-MtCisStrictPresetForPriorityAccount | Should -BeTrue
        $script:Investigate | Should -BeTrue
    }

    It 'fails when the Strict anti-phishing policy is missing, even without tagged priority accounts' {
        $script:Vips = @()
        $script:AntiPhish = $null
        Test-MtCisStrictPresetForPriorityAccount | Should -BeFalse
        $script:Result | Should -Match 'Strict anti-phishing policy not found'
    }

    It 'fails when user impersonation protection is off, even though the priority account is listed' {
        $script:AntiPhish.EnableTargetedUserProtection = $false
        Test-MtCisStrictPresetForPriorityAccount | Should -BeFalse
        $script:Result | Should -Match 'User impersonation protection is off'
    }

    It 'names the disabled rule and the missing priority accounts, without saying accounts lack protection' {
        $script:Vips = @()
        $script:AtpRule = Get-StrictRuleFixture -Conditions @{ State = 'Disabled' }
        Test-MtCisStrictPresetForPriorityAccount | Should -BeFalse
        $script:Result | Should -Not -Match 'does not protect every priority account'
        $script:Result | Should -Match 'no priority accounts are tagged'
        $script:Result | Should -Match 'Rule is not enabled'
    }
}
