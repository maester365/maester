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

        It 'excludes #EXT# member users whose home tenant has inbound MFA trust enabled' {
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
                            id         = $script:TrustedExtId
                            identities = @([pscustomobject]@{ signInType = 'federated'; issuer = "https://sts.windows.net/$($script:TrustedTenantId)/" })
                        })
                }
                return @()
            }

            Test-MtCisAllMembersMfaCapable | Should -BeTrue
            $script:TestResult | Should -Match 'Excluded 1 external'
            $script:TestResult | Should -Match $script:TrustedTenantId
        }

        It 'keeps #EXT# member users from partners that do not trust MFA even when default trust is enabled' {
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
                        [pscustomobject]@{ id = $script:TrustedExtId; identities = @([pscustomobject]@{ signInType = 'federated'; issuer = "https://sts.windows.net/$($script:TrustedTenantId)/" }) }
                        [pscustomobject]@{ id = $script:UntrustedExtId; identities = @([pscustomobject]@{ signInType = 'federated'; issuer = "https://sts.windows.net/$($script:UntrustedTenantId)/" }) }
                    )
                }
                return @()
            }

            Test-MtCisAllMembersMfaCapable | Should -BeFalse
            $script:TestResult | Should -Match 'bob\\_untrusted\.com'
            $script:TestResult | Should -Not -Match 'alice\\_trusted\.com'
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
    }
}
