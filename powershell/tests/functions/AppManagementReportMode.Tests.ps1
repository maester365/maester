Describe 'App management restrictions in report mode' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        $script:fixtures = (Resolve-Path "$PSScriptRoot/../fixtures/graph-replay").Path

        Mock Invoke-MtGraphTransport -ModuleName Maester -MockWith { [pscustomobject]@{ value = @() } }
        # Fixtures do not store request headers, so answer as Microsoft Graph does: audit is only returned to a request
        # that asks for unknown enum members, any other gets unknownFutureValue.
        Mock Invoke-MtGraphTransport -ModuleName Maester -ParameterFilter { "$Uri" -like '*policies/defaultAppManagementPolicy' } -MockWith {
            $state = if ($Headers['Prefer'] -eq 'include-unknown-enum-members') { 'audit' } else { 'unknownFutureValue' }
            [pscustomobject]@{
                isEnabled                    = $true
                applicationRestrictions      = [pscustomobject]@{ redirectUris = [pscustomobject]@{
                        uriWithWildcard      = [pscustomobject]@{ state = $state }
                        uriWithBlockedScheme = [pscustomobject]@{ state = $state; blockedSchemes = @('http') }
                    }
                }
                servicePrincipalRestrictions = [pscustomobject]@{ credentials = [pscustomobject]@{
                        foreignServicePrincipalCredentialAddition = [pscustomobject]@{ state = $state }
                    }
                }
            }
        }
        Mock Invoke-MtGraphTransport -ModuleName Maester -ParameterFilter { "$Uri" -like '*policies/appManagementPolicies' } -MockWith {
            $state = if ($Headers['Prefer'] -eq 'include-unknown-enum-members') { 'audit' } else { 'unknownFutureValue' }
            [pscustomobject]@{ value = @(
                    [pscustomobject]@{
                        displayName  = 'Pilot apps'
                        isEnabled    = $true
                        restrictions = [pscustomobject]@{ applicationRestrictions = [pscustomobject]@{ redirectUris = [pscustomobject]@{
                                    uriWithWildcard = [pscustomobject]@{ state = $state }
                                }
                            }
                        }
                    }
                )
            }
        }
    }

    AfterEach { Disable-MtGraphFixture }

    It 'MT.1290 says that Block foreign service principal credentials is in report mode' {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:fixtures -Scenario mt1290-no-foreign-credentials
        $row = Invoke-MtTest -Id MT.1290 -Config @{} -WarningAction SilentlyContinue

        $row.Result | Should -Be 'Passed'
        $row.ResultDetail.TestResult | Should -Match 'credentials is in report mode'
    }

    It 'MT.1313 says that the redirect URI restrictions and a custom policy are in report mode' {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:fixtures -Scenario well-configured
        $row = Invoke-MtTest -Id MT.1313 -Config @{} -WarningAction SilentlyContinue

        $row.Result | Should -Be 'Failed'
        $row.ResultDetail.TestResult | Should -Match 'wildcards\*\* is in report mode'
        $row.ResultDetail.TestResult | Should -Match '\| Block redirect URIs with wildcards \| Report only \|'
        $row.ResultDetail.TestResult | Should -Match 'Pilot apps: uriWithWildcard \(audit\)'
    }
}
