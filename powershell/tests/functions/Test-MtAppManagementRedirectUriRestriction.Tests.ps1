Describe 'App management redirect URI restriction check' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtAppManagementRedirectUriRestriction

        function Get-TestPolicy {
            param(
                [string] $WildcardState = 'enabled',
                [bool] $WildcardInPath = $false,
                [string] $SchemeState = 'enabled',
                [string[]] $BlockedSchemes = @('http'),
                [string[]] $GlobalExempt = @(),
                [string[]] $WebExempt = @(),
                [string[]] $PublicClientExempt = @('http://localhost', 'http://127.0.0.1'),
                [object] $AllowedScheme = $null,
                [string] $CreatedAfter = '0001-01-01T00:00:00Z',
                [object] $ExcludeActors = $null,
                [bool] $PolicyEnabled = $true,
                [switch] $NoRedirectUris
            )

            $RedirectUris = $null
            if (-not $NoRedirectUris) {
                $RedirectUris = [pscustomobject]@{
                    uriWithWildcard         = [pscustomobject]@{
                        state                               = $WildcardState
                        restrictForAppsCreatedAfterDateTime = $CreatedAfter
                        excludeActors                       = $ExcludeActors
                        excludeFormats                      = [pscustomobject]@{
                            excludeWildcardsInPath            = $WildcardInPath
                            excludeWildcardsInPathWithDomains = @()
                        }
                    }
                    uriWithBlockedScheme    = [pscustomobject]@{
                        state                               = $SchemeState
                        restrictForAppsCreatedAfterDateTime = $CreatedAfter
                        excludeActors                       = $null
                        blockedSchemes                      = $BlockedSchemes
                        exemptFormats                       = $GlobalExempt
                        web                                 = [pscustomobject]@{ blockedSchemes = @(); exemptFormats = $WebExempt }
                        spa                                 = [pscustomobject]@{ blockedSchemes = @(); exemptFormats = @() }
                        publicClient                        = [pscustomobject]@{ blockedSchemes = @(); exemptFormats = $PublicClientExempt }
                    }
                    uriWithoutAllowedScheme = $AllowedScheme
                    uriWithBlockedDomain    = $null
                    uriWithoutAllowedDomain = $null
                }
            }

            return [pscustomobject]@{
                id                      = 'fa4efa4e-0000-4000-8000-000000001313'
                isEnabled               = $PolicyEnabled
                applicationRestrictions = [pscustomobject]@{ redirectUris = $RedirectUris }
            }
        }
    }

    BeforeEach {
        $script:TestResult = $null
        $script:Policy = Get-TestPolicy
        $script:CustomPolicies = @()

        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result)

            $script:TestResult = $Result
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            param($RelativeUri)

            if ($RelativeUri -eq 'policies/defaultAppManagementPolicy') {
                return $script:Policy
            }
            return $script:CustomPolicies
        }
    }

    It 'passes when wildcards and http are blocked and only public client loopback is exempt' {
        Test-MtAppManagementRedirectUriRestriction | Should -BeTrue
        $script:TestResult | Should -Match 'Well done'
        $script:TestResult | Should -Not -Match '\*\*Review:'
    }

    It 'reads the policy from the beta endpoint' {
        Test-MtAppManagementRedirectUriRestriction | Out-Null
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -ParameterFilter {
            $RelativeUri -eq 'policies/defaultAppManagementPolicy' -and $ApiVersion -eq 'beta'
        }
    }

    It 'fails when no redirect URI restriction is configured' {
        $script:Policy = Get-TestPolicy -NoRedirectUris

        Test-MtAppManagementRedirectUriRestriction | Should -BeFalse
        $script:TestResult | Should -Match 'wildcards\*\* is off'
        $script:TestResult | Should -Match 'aren''t blocked for web apps and single-page apps'
    }

    It 'fails when the policy is turned off' {
        $script:Policy = Get-TestPolicy -PolicyEnabled $false

        Test-MtAppManagementRedirectUriRestriction | Should -BeFalse
        $script:TestResult | Should -Match 'policy is turned off'
    }

    It 'fails when the restrictions are in report mode' {
        $script:Policy = Get-TestPolicy -WildcardState 'audit' -SchemeState 'audit'

        Test-MtAppManagementRedirectUriRestriction | Should -BeFalse
        $script:TestResult | Should -Match 'wildcards\*\* is in report mode'
        $script:TestResult | Should -Match 'scheme restriction is in report mode'
        $script:TestResult | Should -Match '\| Report only \|'
    }

    It 'fails when wildcards are allowed in every path' {
        $script:Policy = Get-TestPolicy -WildcardInPath $true

        Test-MtAppManagementRedirectUriRestriction | Should -BeFalse
        $script:TestResult | Should -Match 'Allow wildcards in all paths'
    }

    It 'fails when http to a public host is exempt' {
        $script:Policy = Get-TestPolicy -GlobalExempt 'http://legacy.contoso.com'

        Test-MtAppManagementRedirectUriRestriction | Should -BeFalse
        $script:TestResult | Should -Match 'aren''t blocked for web apps and single-page apps'
    }

    It 'fails when http is not among the blocked schemes' {
        $script:Policy = Get-TestPolicy -BlockedSchemes 'urn'

        Test-MtAppManagementRedirectUriRestriction | Should -BeFalse
    }

    It 'passes when every scheme is blocked' {
        $script:Policy = Get-TestPolicy -BlockedSchemes '*'

        Test-MtAppManagementRedirectUriRestriction | Should -BeTrue
    }

    It 'passes and asks for review when loopback is exempt for web apps' {
        $script:Policy = Get-TestPolicy -WebExempt 'http://localhost'

        Test-MtAppManagementRedirectUriRestriction | Should -BeTrue
        $script:TestResult | Should -Match 'HTTP loopback addresses are exempt for web or single-page app'
    }

    It 'passes with a scheme allow list that leaves out http for web and single-page apps' {
        $Allowed = [pscustomobject]@{
            state          = 'enabled'
            allowedSchemes = @('https')
            web            = [pscustomobject]@{ allowedSchemes = @() }
            spa            = [pscustomobject]@{ allowedSchemes = @() }
            publicClient   = [pscustomobject]@{ allowedSchemes = @('*') }
        }
        $script:Policy = Get-TestPolicy -SchemeState 'disabled' -AllowedScheme $Allowed

        Test-MtAppManagementRedirectUriRestriction | Should -BeTrue
    }

    It 'fails with a scheme allow list that allows every scheme for web apps' {
        $Allowed = [pscustomobject]@{
            state          = 'enabled'
            allowedSchemes = @('https')
            web            = [pscustomobject]@{ allowedSchemes = @('*') }
            spa            = [pscustomobject]@{ allowedSchemes = @() }
            publicClient   = $null
        }
        $script:Policy = Get-TestPolicy -SchemeState 'disabled' -AllowedScheme $Allowed

        Test-MtAppManagementRedirectUriRestriction | Should -BeFalse
        $script:TestResult | Should -Match 'aren''t blocked for web apps\.'
    }

    It 'notes a creation-date scope and caller exclusions' {
        $Actors = [pscustomobject]@{
            customSecurityAttributes = @([pscustomobject]@{ id = 'PolicyExemptions_AppManagementExemption'; operator = 'equals'; value = 'RedirectUri' })
        }
        $script:Policy = Get-TestPolicy -CreatedAfter '2026-06-01T00:00:00Z' -ExcludeActors $Actors

        Test-MtAppManagementRedirectUriRestriction | Should -BeTrue
        $script:TestResult | Should -Match 'only applies to apps created after 2026-06-01'
        $script:TestResult | Should -Match 'PolicyExemptions_AppManagementExemption equals RedirectUri'
    }

    It 'lists custom policies that turn a restriction off' {
        $script:CustomPolicies = @(
            [pscustomobject]@{
                displayName  = 'Legacy portal exemption'
                isEnabled    = $true
                restrictions = [pscustomobject]@{
                    applicationRestrictions = [pscustomobject]@{
                        redirectUris = [pscustomobject]@{ uriWithWildcard = [pscustomobject]@{ state = 'disabled' } }
                    }
                }
            }
            [pscustomobject]@{
                displayName  = 'Disabled policy'
                isEnabled    = $false
                restrictions = [pscustomobject]@{
                    applicationRestrictions = [pscustomobject]@{
                        redirectUris = [pscustomobject]@{ uriWithWildcard = [pscustomobject]@{ state = 'disabled' } }
                    }
                }
            }
        )

        Test-MtAppManagementRedirectUriRestriction | Should -BeTrue
        $script:TestResult | Should -Match 'Legacy portal exemption: uriWithWildcard \(disabled\)'
        $script:TestResult | Should -Not -Match 'Disabled policy'
    }
}
