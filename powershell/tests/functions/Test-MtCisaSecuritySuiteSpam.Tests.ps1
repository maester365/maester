BeforeAll {
    $testRoot = Resolve-Path (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', '..')
    . (Join-Path -Path $testRoot -ChildPath 'powershell' -AdditionalChildPath 'internal', 'checks', 'cisa', 'exchange', 'Get-MtExoActiveSpamPolicyEvaluation.ps1')
    . (Join-Path -Path $testRoot -ChildPath 'tests' -AdditionalChildPath 'cisa', 'exchange', 'Test.CISA.MS.SECURITYSUITE.6.1.ps1')
    . (Join-Path -Path $testRoot -ChildPath 'tests' -AdditionalChildPath 'cisa', 'exchange', 'Test.CISA.MS.SECURITYSUITE.6.2.ps1')
}
Describe 'CISA Security Suite spam filter checks' {
    BeforeEach {
        Mock Add-MtTestResultDetail {}
    }

    It 'uses active all-recipient spam-policy precedence and checks the strict preset first' {
        $script:exoResponses = @{
            HostedContentFilterPolicy = @(
                [pscustomobject]@{
                    Identity = 'Strict'; RecommendedPolicyType = 'Strict'; IsDefault = $false
                    SpamAction = 'Quarantine'; HighConfidenceSpamAction = 'Delete'
                    PhishSpamAction = 'Redirect'; HighConfidencePhishAction = 'MoveToJmf'
                },
                [pscustomobject]@{
                    Identity = 'Custom'; RecommendedPolicyType = 'Custom'; IsDefault = $false
                    SpamAction = 'Deliver'; HighConfidenceSpamAction = 'Deliver'
                    PhishSpamAction = 'Deliver'; HighConfidencePhishAction = 'Deliver'
                },
                [pscustomobject]@{
                    Identity = 'Default'; RecommendedPolicyType = 'Custom'; IsDefault = $true
                    SpamAction = 'Deliver'; HighConfidenceSpamAction = 'Deliver'
                    PhishSpamAction = 'Deliver'; HighConfidencePhishAction = 'Deliver'
                }
            )
            EOPProtectionPolicyRule = @(
                [pscustomobject]@{
                    Identity = 'Strict Preset Security Policy'; HostedContentFilterPolicy = 'Strict'
                    State = 'Enabled'; SentTo = @(); SentToMemberOf = @(); RecipientDomainIs = @()
                }
            )
            HostedContentFilterRule = @(
                [pscustomobject]@{
                    Identity = 'Custom'; HostedContentFilterPolicy = 'Custom'; State = 'Enabled'
                    SentTo = @(); SentToMemberOf = @(); RecipientDomainIs = @()
                    ExceptIfSentTo = @(); ExceptIfSentToMemberOf = @(); ExceptIfRecipientDomainIs = @()
                }
            )
            AcceptedDomain = @()
        }
        Mock Get-MtExo { $script:exoResponses[$Request] }

        Test-MtCisaSpamAction | Should -BeTrue

        $script:exoResponses.HostedContentFilterPolicy[0].HighConfidencePhishAction = 'Deliver'
        Test-MtCisaSpamAction | Should -BeFalse
    }

    It 'checks the default spam policy when no higher-priority policy is compliant' {
        $script:exoResponses = @{
            HostedContentFilterPolicy = @(
                [pscustomobject]@{
                    Identity = 'Default'; RecommendedPolicyType = 'Custom'; IsDefault = $true
                    SpamAction = 'Deliver'; HighConfidenceSpamAction = 'Quarantine'
                    PhishSpamAction = 'Quarantine'; HighConfidencePhishAction = 'Quarantine'
                }
            )
            EOPProtectionPolicyRule = @()
            HostedContentFilterRule = @()
            AcceptedDomain = @()
        }
        Mock Get-MtExo { $script:exoResponses[$Request] }

        Test-MtCisaSpamAction | Should -BeFalse

        $script:exoResponses.HostedContentFilterPolicy[0].SpamAction = 'Delete'
        Test-MtCisaSpamAction | Should -BeTrue
    }

    It 'labels default policies accurately and describes an unshielded pass neutrally' {
        $script:exoResponses = @{
            HostedContentFilterPolicy = @(
                [pscustomobject]@{
                    Identity = 'Default'; RecommendedPolicyType = 'Custom'; IsDefault = $true
                    SpamAction = 'MoveToJmf'; HighConfidenceSpamAction = 'Quarantine'
                    PhishSpamAction = 'Delete'; HighConfidencePhishAction = 'Redirect'
                    AllowedSenderDomains = @()
                }
            )
            EOPProtectionPolicyRule = @()
            HostedContentFilterRule = @()
            AcceptedDomain = @()
        }
        Mock Get-MtExo { $script:exoResponses[$Request] }

        Test-MtCisaSpamAction | Should -BeTrue
        Test-MtCisaSpamBypass | Should -BeTrue

        Should -Invoke Add-MtTestResultDetail -Times 2 -Exactly -ParameterFilter {
            $Result -match '\| Default \| Default \|' -and
            $Result -match 'All active policies were evaluated; no policy was shielded by a compliant higher-priority preset or custom policy\.'
        }
    }

    It 'errors when a domain-scoped spam rule cannot be checked because accepted domains are unavailable' {
        $script:exoResponses = @{
            HostedContentFilterPolicy = @()
            EOPProtectionPolicyRule = @()
            HostedContentFilterRule = @(
                [pscustomobject]@{
                    Identity = 'Custom'; HostedContentFilterPolicy = 'Custom'; State = 'Enabled'
                    SentTo = @(); SentToMemberOf = @(); RecipientDomainIs = @('contoso.com')
                    ExceptIfSentTo = @(); ExceptIfSentToMemberOf = @(); ExceptIfRecipientDomainIs = @()
                }
            )
            AcceptedDomain = @()
        }
        Mock Get-MtExo { $script:exoResponses[$Request] }

        { Test-MtCisaSpamAction } | Should -Throw '*no accepted domains were returned*'
        { Test-MtCisaSpamBypass } | Should -Throw '*no accepted domains were returned*'
    }

    It 'applies allowed-domain checks to active policies using preset precedence' {
        $script:exoResponses = @{
            HostedContentFilterPolicy = @(
                [pscustomobject]@{
                    Identity = 'Strict'; RecommendedPolicyType = 'Strict'; IsDefault = $false
                    AllowedSenderDomains = @()
                },
                [pscustomobject]@{
                    Identity = 'Standard'; RecommendedPolicyType = 'Standard'; IsDefault = $false
                    AllowedSenderDomains = @('example.com')
                },
                [pscustomobject]@{
                    Identity = 'Default'; RecommendedPolicyType = 'Custom'; IsDefault = $true
                    AllowedSenderDomains = @('example.com')
                }
            )
            EOPProtectionPolicyRule = @(
                [pscustomobject]@{
                    Identity = 'Strict Preset Security Policy'; HostedContentFilterPolicy = 'Strict'
                    State = 'Enabled'; SentTo = @(); SentToMemberOf = @(); RecipientDomainIs = @()
                },
                [pscustomobject]@{
                    Identity = 'Standard Preset Security Policy'; HostedContentFilterPolicy = 'Standard'
                    State = 'Enabled'; SentTo = @(); SentToMemberOf = @(); RecipientDomainIs = @()
                }
            )
            HostedContentFilterRule = @()
            AcceptedDomain = @([pscustomobject]@{ DomainName = 'contoso.com' })
        }
        Mock Get-MtExo { $script:exoResponses[$Request] }

        Test-MtCisaSpamBypass | Should -BeTrue

        $script:exoResponses.HostedContentFilterPolicy[0].AllowedSenderDomains = @('example.com')
        Test-MtCisaSpamBypass | Should -BeFalse
    }

    It 'allows a compliant all-recipient custom policy to shield the default policy' {
        $script:exoResponses = @{
            HostedContentFilterPolicy = @(
                [pscustomobject]@{
                    Identity = 'Custom'; RecommendedPolicyType = 'Custom'; IsDefault = $false
                    AllowedSenderDomains = @()
                },
                [pscustomobject]@{
                    Identity = 'Default'; RecommendedPolicyType = 'Custom'; IsDefault = $true
                    AllowedSenderDomains = @('example.com')
                }
            )
            EOPProtectionPolicyRule = @()
            HostedContentFilterRule = @(
                [pscustomobject]@{
                    Identity = 'Custom'; HostedContentFilterPolicy = 'Custom'; State = 'Enabled'
                    SentTo = @(); SentToMemberOf = @(); RecipientDomainIs = @('CONTOSO.COM')
                    ExceptIfSentTo = @(); ExceptIfSentToMemberOf = @(); ExceptIfRecipientDomainIs = @()
                }
            )
            AcceptedDomain = @([pscustomobject]@{ DomainName = 'contoso.com' })
        }
        Mock Get-MtExo { $script:exoResponses[$Request] }

        Test-MtCisaSpamBypass | Should -BeTrue

        $script:exoResponses.HostedContentFilterPolicy[0].AllowedSenderDomains = @('example.com')
        Test-MtCisaSpamBypass | Should -BeFalse
    }

    It 'ignores inactive preset policies when checking allowed domains' {
        $script:exoResponses = @{
            HostedContentFilterPolicy = @(
                [pscustomobject]@{
                    Identity = 'Strict'; RecommendedPolicyType = 'Strict'; IsDefault = $false
                    AllowedSenderDomains = @('example.com')
                },
                [pscustomobject]@{
                    Identity = 'Default'; RecommendedPolicyType = 'Custom'; IsDefault = $true
                    AllowedSenderDomains = @()
                }
            )
            EOPProtectionPolicyRule = @(
                [pscustomobject]@{
                    Identity = 'Strict Preset Security Policy'; HostedContentFilterPolicy = 'Strict'
                    State = 'Disabled'; SentTo = @(); SentToMemberOf = @(); RecipientDomainIs = @()
                }
            )
            HostedContentFilterRule = @()
            AcceptedDomain = @([pscustomobject]@{ DomainName = 'contoso.com' })
        }
        Mock Get-MtExo { $script:exoResponses[$Request] }

        Test-MtCisaSpamBypass | Should -BeTrue
    }
}
