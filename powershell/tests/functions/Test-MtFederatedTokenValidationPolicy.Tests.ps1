Describe 'Test-MtFederatedTokenValidationPolicy (MT.1316)' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\Maester.psd1" -Force
        . "$PSScriptRoot\..\helpers\Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtFederatedTokenValidationPolicy
    }

    BeforeEach {
        $script:capturedResult = $null
        Mock Add-MtTestResultDetail -ModuleName Maester {
            param($Result, $SkippedBecause, $SkippedCustomReason, [switch]$Investigate)
            $script:capturedResult = [pscustomobject]@{
                Result              = $Result
                SkippedBecause      = $SkippedBecause
                SkippedCustomReason = $SkippedCustomReason
                Investigate         = $Investigate.IsPresent
            }
        }
    }

    It 'Skips when the tenant has no verified federated domains' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'domains' } {
            @(
                [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; authenticationType = 'Managed'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'contoso.com'; authenticationType = 'Managed'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'unverified.com'; authenticationType = 'Federated'; isVerified = $false; isRoot = $true }
            )
        }

        $result = Test-MtFederatedTokenValidationPolicy
        $result | Should -BeNullOrEmpty
        $script:capturedResult.SkippedBecause | Should -Be 'NotApplicable'
        $script:capturedResult.Result | Should -Match 'no verified federated domains'
    }

    It 'Passes when validatingDomains.rootDomains is all' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'domains' } {
            @(
                [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; authenticationType = 'Managed'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'contoso.com'; authenticationType = 'Federated'; isVerified = $true; isRoot = $true }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/federatedTokenValidationPolicy' } {
            [pscustomobject]@{
                validatingDomains = [pscustomobject]@{
                    '@odata.type' = '#microsoft.graph.allDomains'
                    rootDomains   = 'all'
                }
            }
        }

        Test-MtFederatedTokenValidationPolicy | Should -BeTrue
        $script:capturedResult.Result | Should -Match 'Well done'
        Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $RelativeUri -eq 'policies/federatedTokenValidationPolicy' -and ($null -eq $ApiVersion -or $ApiVersion -eq 'v1.0')
        }
    }

    It 'Passes when allManagedAndEnumeratedFederated covers all verified federated root domains (including subdomains)' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'domains' } {
            @(
                [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; authenticationType = 'Managed'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'contoso.com'; authenticationType = 'Federated'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'sub.contoso.com'; authenticationType = 'Federated'; isVerified = $true; isRoot = $false }
                [pscustomobject]@{ id = 'fabrikam.com'; authenticationType = 'Federated'; isVerified = $true; isRoot = $true }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/federatedTokenValidationPolicy' } {
            [pscustomobject]@{
                validatingDomains = [pscustomobject]@{
                    '@odata.type' = '#microsoft.graph.enumeratedDomains'
                    rootDomains   = 'allManagedAndEnumeratedFederated'
                    domainNames   = @('contoso.com', 'fabrikam.com')
                }
            }
        }

        Test-MtFederatedTokenValidationPolicy | Should -BeTrue
    }

    It 'Passes when enumerated covers every verified managed and federated root domain' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'domains' } {
            @(
                [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; authenticationType = 'Managed'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'contoso.com'; authenticationType = 'Federated'; isVerified = $true; isRoot = $true }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/federatedTokenValidationPolicy' } {
            [pscustomobject]@{
                validatingDomains = [pscustomobject]@{
                    '@odata.type' = '#microsoft.graph.enumeratedDomains'
                    rootDomains   = 'enumerated'
                    domainNames   = @('contoso.onmicrosoft.com', 'contoso.com')
                }
            }
        }

        Test-MtFederatedTokenValidationPolicy | Should -BeTrue
    }

    It 'Fails when validation is disabled or incomplete (<Label>)' -ForEach @(
        @{
            Label  = 'rootDomains is none'
            Policy = [pscustomobject]@{ validatingDomains = [pscustomobject]@{ rootDomains = 'none' } }
        }
        @{
            Label  = 'rootDomains is allManaged only'
            Policy = [pscustomobject]@{ validatingDomains = [pscustomobject]@{ rootDomains = 'allManaged' } }
        }
        @{
            Label  = 'rootDomains is allFederated only'
            Policy = [pscustomobject]@{ validatingDomains = [pscustomobject]@{ rootDomains = 'allFederated' } }
        }
        @{
            Label  = 'allManagedAndEnumeratedFederated misses a federated root domain'
            Policy = [pscustomobject]@{
                validatingDomains = [pscustomobject]@{
                    rootDomains = 'allManagedAndEnumeratedFederated'
                    domainNames = @('contoso.com')
                }
            }
        }
        @{
            Label  = 'enumerated misses a managed root domain'
            Policy = [pscustomobject]@{
                validatingDomains = [pscustomobject]@{
                    rootDomains = 'enumerated'
                    domainNames = @('contoso.com', 'fabrikam.com')
                }
            }
        }
        @{
            Label  = 'validatingDomains is missing'
            Policy = [pscustomobject]@{}
        }
    ) {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'domains' } {
            @(
                [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; authenticationType = 'Managed'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'contoso.com'; authenticationType = 'Federated'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'fabrikam.com'; authenticationType = 'Federated'; isVerified = $true; isRoot = $true }
            )
        }
        $pol = $Policy
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/federatedTokenValidationPolicy' } {
            $pol
        }.GetNewClosure()

        Test-MtFederatedTokenValidationPolicy | Should -BeFalse
    }

    It 'Fails and interpolates unrecognized rootDomains values without escaping errors' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'domains' } {
            @(
                [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; authenticationType = 'Managed'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'contoso.com'; authenticationType = 'Federated'; isVerified = $true; isRoot = $true }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/federatedTokenValidationPolicy' } {
            [pscustomobject]@{
                validatingDomains = [pscustomobject]@{
                    rootDomains = 'unknownFutureValue'
                }
            }
        }

        Test-MtFederatedTokenValidationPolicy | Should -BeFalse
        $script:capturedResult.Result | Should -Match 'unrecognized `rootDomains` value \(`unknownFutureValue`\)'
        $script:capturedResult.Result | Should -Not -Match "`r"
    }

    It 'Returns Investigate when Graph returns HTTP 404 (no explicit policy configured)' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'domains' } {
            @(
                [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; authenticationType = 'Managed'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'contoso.com'; authenticationType = 'Federated'; isVerified = $true; isRoot = $true }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/federatedTokenValidationPolicy' } {
            $ex = [System.Net.Http.HttpRequestException]::new('Response status code does not indicate success: 404 (Not Found).', $null, [System.Net.HttpStatusCode]::NotFound)
            throw $ex
        }

        $result = Test-MtFederatedTokenValidationPolicy
        $result | Should -BeNullOrEmpty
        $script:capturedResult.Investigate | Should -BeTrue
        $script:capturedResult.Result | Should -Match 'HTTP 404'
        $script:capturedResult.Result | Should -Match 'contoso\.com'
    }

    It 'Rethrows non-404 Graph errors' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'domains' } {
            @(
                [pscustomobject]@{ id = 'contoso.onmicrosoft.com'; authenticationType = 'Managed'; isVerified = $true; isRoot = $true }
                [pscustomobject]@{ id = 'contoso.com'; authenticationType = 'Federated'; isVerified = $true; isRoot = $true }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'policies/federatedTokenValidationPolicy' } {
            $ex = [System.Net.Http.HttpRequestException]::new('Response status code does not indicate success: 500 (Internal Server Error).', $null, [System.Net.HttpStatusCode]::InternalServerError)
            throw $ex
        }

        { Test-MtFederatedTokenValidationPolicy } | Should -Throw '*500*'
    }
}
