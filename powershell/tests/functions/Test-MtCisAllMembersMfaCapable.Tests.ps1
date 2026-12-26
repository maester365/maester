Describe 'Test-MtCisAllMembersMfaCapable (CIS.M365.5.2.3.4)' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # The native-test function is not exported; reach it the same way the other native tests do.
        Use-MtModuleFunction -Name Test-MtCisAllMembersMfaCapable

        $script:GroupId = 'fa4efa4e-0000-4000-8000-0000000b0001'
        $script:MemberId = 'fa4efa4e-0000-4000-8000-0000000a0003'
    }

    BeforeEach {
        $script:TestResult = $null
        Mock -ModuleName Maester Add-MtTestResultDetail { $script:TestResult = $Result }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            if ($RelativeUri -like 'reports/*') {
                return @([pscustomobject]@{ id = $script:MemberId; userType = 'Member'; userDisplayName = 'Break glass'; userPrincipalName = 'bg@contoso.onmicrosoft.com'; isAdmin = $true })
            }
            if ($RelativeUri -eq "groups/$($script:GroupId)/transitiveMembers") { return @([pscustomobject]@{ id = $script:MemberId }) }
            return @()
        }
    }

    It 'labels a member of a configured emergency access group' {
        Mock -ModuleName Maester Get-MtEmergencyAccessAccount { [pscustomobject]@{ ObjectId = $script:GroupId; Type = 'group' } }

        Test-MtCisAllMembersMfaCapable -EmergencyAccessAccounts @(@{ Id = $script:GroupId; Type = 'group' }) | Should -BeFalse
        $script:TestResult | Should -Match 'bg\\@contoso\.onmicrosoft\.com.*[Ee]mergency access'
    }

    It 'still reports the user when the emergency access setting cannot be resolved' {
        Mock -ModuleName Maester Get-MtEmergencyAccessAccount { throw 'Could not resolve configured emergency access object(s)' }

        Test-MtCisAllMembersMfaCapable -EmergencyAccessAccounts @(@{ Id = $script:GroupId; Type = 'group' }) | Should -BeFalse
        $script:TestResult | Should -Match 'bg\\@contoso\.onmicrosoft\.com'
        $script:TestResult | Should -Not -Match '[Ee]mergency access'
    }

    Context 'Multi-Tenant Organization (MTO) inbound MFA trust' {
        BeforeAll {
            $script:TrustedTenantId = '11111111-1111-1111-1111-111111111111'
            $script:UntrustedTenantId = '22222222-2222-2222-2222-222222222222'
            $script:TrustedExtId = 'aaaaaaaa-0000-4000-8000-000000000001'
            $script:UntrustedExtId = 'aaaaaaaa-0000-4000-8000-000000000002'
        }

        It 'excludes ExternalAzureAD #EXT# member users whose home tenant has inbound MFA trust enabled' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ id = $script:TrustedExtId; userType = 'Member'; userDisplayName = 'Alice MTO'; userPrincipalName = 'alice_home.com#EXT#@resource.onmicrosoft.com'; isAdmin = $false })
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/default') {
                    return [pscustomobject]@{ inboundTrust = [pscustomobject]@{ isMfaAccepted = $false } }
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/partners') {
                    return @([pscustomobject]@{ tenantId = $script:TrustedTenantId; inboundTrust = [pscustomobject]@{ isMfaAccepted = $true } })
                }
                if ($RelativeUri -eq 'users') {
                    return @([pscustomobject]@{
                            id                = $script:TrustedExtId
                            mail              = 'alice@home.com'
                            userPrincipalName = 'alice_home.com#EXT#@resource.onmicrosoft.com'
                            identities        = @([pscustomobject]@{ signInType = 'userPrincipalName'; issuer = 'ExternalAzureAD'; issuerAssignedId = 'alice_home.com#EXT#@resource.onmicrosoft.com' })
                        })
                }
                if ($RelativeUri -eq "tenantRelationships/findTenantInformationByDomainName(domainName='home.com')") {
                    return [pscustomobject]@{ tenantId = $script:TrustedTenantId; defaultDomainName = 'home.com' }
                }
                return @()
            }

            Test-MtCisAllMembersMfaCapable | Should -BeTrue
            $script:TestResult | Should -Match 'Excluded 1 external'
            $script:TestResult | Should -Match $script:TrustedTenantId
        }

        It 'keeps ExternalAzureAD #EXT# member users from partners that do not trust MFA even when default trust is enabled' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @(
                        [pscustomobject]@{ id = $script:TrustedExtId; userType = 'Member'; userDisplayName = 'Alice Trusted'; userPrincipalName = 'alice_trusted.com#EXT#@resource.onmicrosoft.com'; isAdmin = $false }
                        [pscustomobject]@{ id = $script:UntrustedExtId; userType = 'Member'; userDisplayName = 'Bob Blocked'; userPrincipalName = 'bob_untrusted.com#EXT#@resource.onmicrosoft.com'; isAdmin = $false }
                    )
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/default') {
                    return [pscustomobject]@{ inboundTrust = [pscustomobject]@{ isMfaAccepted = $true } }
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/partners') {
                    return @([pscustomobject]@{ tenantId = $script:UntrustedTenantId; inboundTrust = [pscustomobject]@{ isMfaAccepted = $false } })
                }
                if ($RelativeUri -eq 'users') {
                    return @(
                        [pscustomobject]@{ id = $script:TrustedExtId; mail = 'alice@trusted.com'; userPrincipalName = 'alice_trusted.com#EXT#@resource.onmicrosoft.com'; identities = @([pscustomobject]@{ signInType = 'userPrincipalName'; issuer = 'ExternalAzureAD' }) }
                        [pscustomobject]@{ id = $script:UntrustedExtId; mail = $null; userPrincipalName = 'bob_untrusted.com#EXT#@resource.onmicrosoft.com'; identities = @([pscustomobject]@{ signInType = 'userPrincipalName'; issuer = 'ExternalAzureAD' }) }
                    )
                }
                if ($RelativeUri -eq "tenantRelationships/findTenantInformationByDomainName(domainName='trusted.com')") {
                    return [pscustomobject]@{ tenantId = $script:TrustedTenantId }
                }
                if ($RelativeUri -eq "tenantRelationships/findTenantInformationByDomainName(domainName='untrusted.com')") {
                    return [pscustomobject]@{ tenantId = $script:UntrustedTenantId }
                }
                return @()
            }

            Test-MtCisAllMembersMfaCapable | Should -BeFalse
            $script:TestResult | Should -Match 'bob\\_untrusted\.com'
            $script:TestResult | Should -Not -Match 'alice\\_trusted\.com'
            $script:TestResult | Should -Match 'Excluded 1 external'
        }

        It 'also supports GUID-bearing federated identity issuers without extra domain lookups' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ id = $script:TrustedExtId; userType = 'Member'; userDisplayName = 'Alice Fed'; userPrincipalName = 'alice_home.com#EXT#@resource.onmicrosoft.com'; isAdmin = $false })
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/default') {
                    return [pscustomobject]@{ inboundTrust = [pscustomobject]@{ isMfaAccepted = $false } }
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/partners') {
                    return @([pscustomobject]@{ tenantId = $script:TrustedTenantId; inboundTrust = [pscustomobject]@{ isMfaAccepted = $true } })
                }
                if ($RelativeUri -eq 'users') {
                    return @([pscustomobject]@{ id = $script:TrustedExtId; identities = @([pscustomobject]@{ signInType = 'federated'; issuer = "https://sts.windows.net/$($script:TrustedTenantId)/" }) })
                }
                return @()
            }

            Test-MtCisAllMembersMfaCapable | Should -BeTrue
            $script:TestResult | Should -Match 'Excluded 1 external'
        }

        It 'fails safe and reports #EXT# users when cross-tenant access policies cannot be read' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ id = $script:TrustedExtId; userType = 'Member'; userDisplayName = 'Alice MTO'; userPrincipalName = 'alice_home.com#EXT#@resource.onmicrosoft.com'; isAdmin = $false })
                }
                if ($RelativeUri -like 'policies/crossTenantAccessPolicy/*') {
                    throw '403 Forbidden'
                }
                return @()
            }

            Test-MtCisAllMembersMfaCapable | Should -BeFalse
            $script:TestResult | Should -Match 'alice\\_home\.com'
        }

        It 'fails safe and reports #EXT# users when user identity lookup fails even with default MFA trust enabled' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ id = $script:TrustedExtId; userType = 'Member'; userDisplayName = 'Alice MTO'; userPrincipalName = 'alice_home.com#EXT#@resource.onmicrosoft.com'; isAdmin = $false })
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/default') {
                    return [pscustomobject]@{ inboundTrust = [pscustomobject]@{ isMfaAccepted = $true } }
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/partners') {
                    return @()
                }
                if ($RelativeUri -eq 'users') {
                    throw '403 Forbidden'
                }
                return @()
            }

            Test-MtCisAllMembersMfaCapable | Should -BeFalse
            $script:TestResult | Should -Match 'alice\\_home\.com'
            $script:TestResult | Should -Not -Match 'Excluded'
        }

        It 'fails safe and reports ExternalAzureAD #EXT# users when findTenantInformationByDomainName fails even with default MFA trust enabled' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @([pscustomobject]@{ id = $script:TrustedExtId; userType = 'Member'; userDisplayName = 'Alice MTO'; userPrincipalName = 'alice_home.com#EXT#@resource.onmicrosoft.com'; isAdmin = $false })
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/default') {
                    return [pscustomobject]@{ inboundTrust = [pscustomobject]@{ isMfaAccepted = $true } }
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/partners') {
                    return @()
                }
                if ($RelativeUri -eq 'users') {
                    return @([pscustomobject]@{ id = $script:TrustedExtId; mail = 'alice@home.com'; identities = @([pscustomobject]@{ signInType = 'userPrincipalName'; issuer = 'ExternalAzureAD' }) })
                }
                if ($RelativeUri -like 'tenantRelationships/findTenantInformationByDomainName*') {
                    throw '403 Forbidden (CrossTenantInformation.ReadBasic.All required)'
                }
                return @()
            }

            Test-MtCisAllMembersMfaCapable | Should -BeFalse
            $script:TestResult | Should -Match 'alice\\_home\.com'
            $script:TestResult | Should -Not -Match 'Excluded'
        }

        It 'does not exclude non-Entra external identities (e.g. google.com, MicrosoftAccount) even when default MFA trust is enabled' {
            Mock -ModuleName Maester Invoke-MtGraphRequest {
                if ($RelativeUri -like 'reports/*') {
                    return @(
                        [pscustomobject]@{ id = $script:TrustedExtId; userType = 'Member'; userDisplayName = 'Carol Google'; userPrincipalName = 'carol_gmail.com#EXT#@resource.onmicrosoft.com'; isAdmin = $false }
                        [pscustomobject]@{ id = $script:UntrustedExtId; userType = 'Member'; userDisplayName = 'Dave MSA'; userPrincipalName = 'dave_outlook.com#EXT#@resource.onmicrosoft.com'; isAdmin = $false }
                    )
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/default') {
                    return [pscustomobject]@{ inboundTrust = [pscustomobject]@{ isMfaAccepted = $true } }
                }
                if ($RelativeUri -eq 'policies/crossTenantAccessPolicy/partners') {
                    return @()
                }
                if ($RelativeUri -eq 'users') {
                    return @(
                        [pscustomobject]@{ id = $script:TrustedExtId; mail = 'carol@gmail.com'; identities = @([pscustomobject]@{ signInType = 'federated'; issuer = 'google.com' }) }
                        [pscustomobject]@{ id = $script:UntrustedExtId; mail = 'dave@outlook.com'; identities = @([pscustomobject]@{ signInType = 'federated'; issuer = 'MicrosoftAccount' }) }
                    )
                }
                return @()
            }

            Test-MtCisAllMembersMfaCapable | Should -BeFalse
            $script:TestResult | Should -Match 'carol\\_gmail\.com'
            $script:TestResult | Should -Match 'dave\\_outlook\.com'
            $script:TestResult | Should -Not -Match 'Excluded'
        }
    }
}
