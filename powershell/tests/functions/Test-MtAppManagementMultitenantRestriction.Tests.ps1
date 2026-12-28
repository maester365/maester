Describe 'Test-MtAppManagementMultitenantRestriction (MT.1317)' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\Maester.psd1" -Force
        . "$PSScriptRoot\..\helpers\Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtAppManagementMultitenantRestriction
    }

    BeforeEach {
        $script:capturedResult = $null
        Mock Add-MtTestResultDetail -ModuleName Maester {
            param($Result)
            $script:capturedResult = $Result
        }
    }

    It 'Passes when default app management policy is enabled and azureAdMultipleOrgs is enforced' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/defaultAppManagementPolicy' } {
            [pscustomobject]@{
                isEnabled               = $true
                applicationRestrictions = [pscustomobject]@{
                    audiences = [pscustomobject]@{
                        azureAdMultipleOrgs      = [pscustomobject]@{ state = 'enabled'; restrictForAppsCreatedAfterDateTime = '0001-01-01T00:00:00Z'; excludeActors = $null }
                        personalMicrosoftAccount = [pscustomobject]@{ state = 'enabled' }
                    }
                }
            }
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/appManagementPolicies' } { @() }

        Test-MtAppManagementMultitenantRestriction | Should -BeTrue
        $script:capturedResult | Should -Match 'Well done'
        $script:capturedResult | Should -Match 'Block multitenant apps.*Enforced'
    }

    It 'Passes and notes approved caller exemptions, creation-date scope, and custom policy overrides' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/defaultAppManagementPolicy' } {
            [pscustomobject]@{
                isEnabled               = $true
                applicationRestrictions = [pscustomobject]@{
                    audiences = [pscustomobject]@{
                        azureAdMultipleOrgs = [pscustomobject]@{
                            state                               = 'enabled'
                            restrictForAppsCreatedAfterDateTime = '2026-06-01T00:00:00Z'
                            excludeActors                       = [pscustomobject]@{
                                customSecurityAttributes = @(
                                    [pscustomobject]@{ id = 'ApprovedMultitenantCreators'; operator = 'equals'; value = 'true' }
                                )
                            }
                        }
                    }
                }
            }
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/appManagementPolicies' } {
            @(
                [pscustomobject]@{
                    displayName  = 'ISV App Exception'
                    isEnabled    = $true
                    restrictions = [pscustomobject]@{
                        applicationRestrictions = [pscustomobject]@{
                            audiences = [pscustomobject]@{
                                azureAdMultipleOrgs = [pscustomobject]@{ state = 'disabled' }
                            }
                        }
                    }
                }
            )
        }

        Test-MtAppManagementMultitenantRestriction | Should -BeTrue
        $script:capturedResult | Should -Match '2026-06-01'
        $script:capturedResult | Should -Match 'ApprovedMultitenantCreators equals true'
        $script:capturedResult | Should -Match 'ISV App Exception: azureAdMultipleOrgs \(disabled\)'
    }

    It 'Fails when <Label>' -ForEach @(
        @{
            Label   = 'default policy is disabled even if azureAdMultipleOrgs is enabled'
            Policy  = [pscustomobject]@{
                isEnabled               = $false
                applicationRestrictions = [pscustomobject]@{
                    audiences = [pscustomobject]@{
                        azureAdMultipleOrgs = [pscustomobject]@{ state = 'enabled' }
                    }
                }
            }
            Pattern = 'tenant default app management policy is turned off'
        }
        @{
            Label   = 'azureAdMultipleOrgs is in report mode (audit)'
            Policy  = [pscustomobject]@{
                isEnabled               = $true
                applicationRestrictions = [pscustomobject]@{
                    audiences = [pscustomobject]@{
                        azureAdMultipleOrgs = [pscustomobject]@{ state = 'audit' }
                    }
                }
            }
            Pattern = 'in report mode'
        }
        @{
            Label   = 'azureAdMultipleOrgs is disabled'
            Policy  = [pscustomobject]@{
                isEnabled               = $true
                applicationRestrictions = [pscustomobject]@{
                    audiences = [pscustomobject]@{
                        azureAdMultipleOrgs = [pscustomobject]@{ state = 'disabled' }
                    }
                }
            }
            Pattern = 'Block multitenant apps.*is off'
        }
        @{
            Label   = 'audiences section is not configured'
            Policy  = [pscustomobject]@{
                isEnabled               = $true
                applicationRestrictions = [pscustomobject]@{}
            }
            Pattern = 'Block multitenant apps.*is off'
        }
    ) {
        $pol = $Policy
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/defaultAppManagementPolicy' } {
            $pol
        }.GetNewClosure()
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/appManagementPolicies' } { @() }

        Test-MtAppManagementMultitenantRestriction | Should -BeFalse
        $script:capturedResult | Should -Match $Pattern
    }
}
