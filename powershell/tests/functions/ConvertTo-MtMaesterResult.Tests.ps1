BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force

    function Get-PesterResultsFixture {
        param(
            [Parameter(Mandatory = $true)]
            [string] $TestName,

            [Parameter(Mandatory = $true)]
            [string] $Result
        )

        $duration = if ($Result -eq 'NotRun') { [TimeSpan]::Zero } else { [TimeSpan]::FromSeconds(1) }
        $pesterTest = [PSCustomObject]@{
            ExpandedName = $TestName
            Result       = $Result
            ErrorRecord  = @()
            ScriptBlock  = [scriptblock]::Create('$true | Should -BeTrue')
            Block        = [PSCustomObject]@{
                Tag          = @('MT.1068')
                ExpandedName = 'MT.1068'
            }
            Duration     = $duration
            Tag          = @('MT.1068')
        }

        return [PSCustomObject]@{
            Tests             = @($pesterTest)
            Containers        = @(
                [PSCustomObject]@{
                    Blocks = @(
                        [PSCustomObject]@{
                            Name   = 'MT.1068'
                            Result = $Result
                            Tag    = @('MT.1068')
                        }
                    )
                }
            )
            Result            = $Result
            ExecutedAt        = [DateTime]::UtcNow
            Duration          = $duration
            UserDuration      = $duration
            DiscoveryDuration = [TimeSpan]::Zero
            FrameworkDuration = [TimeSpan]::Zero
        }
    }
}

Describe 'ConvertTo-MtMaesterResult' {
    BeforeEach {
        InModuleScope Maester {
            $__MtSession.TestResultDetail = @{}
            $__MtSession.MaesterConfig = [PSCustomObject]@{
                GlobalSettings   = [PSCustomObject]@{}
                TestSettings     = @()
                TestSettingsHash = @{}
            }
        }
        Mock Test-MtConnection -ModuleName Maester { $false }
        Mock Get-MtModuleVersion -ModuleName Maester { '0.0.0-test' }
        Mock Get-MtLatestModuleVersion -ModuleName Maester { $null }
    }

    AfterEach {
        InModuleScope Maester {
            $__MtSession.TestResultDetail = @{}
            $__MtSession.MaesterConfig = $null
        }
    }

    It 'Converts GitHub manual-review details to Investigate instead of Skipped' {
        InModuleScope Maester {
            $testName = 'CIS.GH.1.2.3: Ensure repository deletion is limited to specific users'
            $__MtSession.TestResultDetail[$testName] = @{
                TestTitle       = $testName
                TestDescription = 'GitHub repository deletion control.'
                TestResult      = 'Manual review required - members_can_delete_repositories is true.'
                TestSkipped     = $null
                SkippedReason   = $null
                TestInvestigate = $true
                Severity        = 'High'
                Service         = 'GitHub'
            }

            $pesterTest = [PSCustomObject]@{
                ExpandedName = $testName
                Result       = 'Passed'
                ErrorRecord  = @()
                ScriptBlock  = [scriptblock]::Create('$result = Test-MtCisGitHubRepositoryDeletionLimited')
                Block        = [PSCustomObject]@{
                    Tag          = @('CIS.GH.1.2.3', 'CIS GH')
                    ExpandedName = 'CIS'
                }
                Duration     = [TimeSpan]::FromSeconds(1)
                Tag          = @('CIS.GH.1.2.3')
            }
            $pesterResults = [PSCustomObject]@{
                Tests             = @($pesterTest)
                Containers        = @(
                    [PSCustomObject]@{
                        Blocks = @(
                            [PSCustomObject]@{
                                Name   = 'CIS'
                                Result = 'Passed'
                                Tag    = @('CIS')
                            }
                        )
                    }
                )
                Result            = 'Passed'
                ExecutedAt        = [DateTime]::UtcNow
                Duration          = [TimeSpan]::FromSeconds(1)
                UserDuration      = [TimeSpan]::FromSeconds(1)
                DiscoveryDuration = [TimeSpan]::Zero
                FrameworkDuration = [TimeSpan]::Zero
            }

            $result = ConvertTo-MtMaesterResult -PesterResults $pesterResults

            $result.Tests[0].Result | Should -Be 'Investigate'
            $result.InvestigateCount | Should -Be 1
            $result.SkippedCount | Should -Be 0
            $result.Tests[0].ResultDetail.TestResult | Should -Match 'Manual review required'
        }
    }

    It 'Classifies a crashed Pester row as Error and a failed assertion as Failed' -ForEach @(
        @{ Case = 'failed assertion';         ErrorId = 'PesterAssertionFailed';   Expected = 'Failed' }
        @{ Case = 'throw on a string';        ErrorId = 'boom';                    Expected = 'Error' }
        @{ Case = 'TimeoutException';         ErrorId = 'took too long';           Expected = 'Error' }
        @{ Case = 'CommandNotFoundException'; ErrorId = 'CommandNotFoundException'; Expected = 'Error' }
    ) {
        # The classification used to match an allowlist of five exception type names on
        # CategoryInfo.Reason, so a crash outside that list kept $test.Result, which for a crashed
        # test is Failed, and was counted in FailedCount as a compliance failure. Measured against
        # Pester: only a failed assertion carries FullyQualifiedErrorId 'PesterAssertionFailed'.
        InModuleScope Maester -Parameters @{ ErrorId = $ErrorId; Expected = $Expected } {
            param($ErrorId, $Expected)

            $pesterTest = [PSCustomObject]@{
                ExpandedName = 'MT.1068: a test that ended badly'
                Result       = 'Failed'
                ErrorRecord  = @([PSCustomObject]@{ FullyQualifiedErrorId = $ErrorId })
                ScriptBlock  = [scriptblock]::Create('$true | Should -BeTrue')
                Block        = [PSCustomObject]@{ Tag = @('MT.1068'); ExpandedName = 'MT.1068' }
                Duration     = [TimeSpan]::FromSeconds(1)
                Tag          = @('MT.1068')
            }
            $pesterResults = [PSCustomObject]@{
                Tests             = @($pesterTest)
                Containers        = @(
                    [PSCustomObject]@{
                        Blocks = @([PSCustomObject]@{ Name = 'MT.1068'; Result = 'Failed'; Tag = @('MT.1068') })
                    }
                )
                Result            = 'Failed'
                ExecutedAt        = [DateTime]::UtcNow
                Duration          = [TimeSpan]::FromSeconds(1)
                UserDuration      = [TimeSpan]::FromSeconds(1)
                DiscoveryDuration = [TimeSpan]::Zero
                FrameworkDuration = [TimeSpan]::Zero
            }

            $result = ConvertTo-MtMaesterResult -PesterResults $pesterResults

            $result.Tests[0].Result | Should -Be $Expected
            if ($Expected -eq 'Error') {
                $result.ErrorCount | Should -Be 1
                $result.FailedCount | Should -Be 0 -Because 'a crash is not a compliance failure and must not inflate FailedCount'
            } else {
                $result.FailedCount | Should -Be 1
                $result.ErrorCount | Should -Be 0
            }
        }
    }

    It 'Keeps a skipped Pester row Skipped even though Pester implements a skip by throwing' {
        # Pester implements Set-ItResult -Skipped by throwing, so a skipped row also carries an
        # ErrorRecord. Only rows Pester reports as Failed are candidates for reclassification.
        InModuleScope Maester {
            $testName = 'MT.1068: a test that skipped itself'
            $__MtSession.TestResultDetail[$testName] = @{
                TestTitle       = $testName
                TestDescription = 'Skipped by the test body.'
                TestResult      = 'Skipped'
                TestSkipped     = 'NotConnectedAzure'
                SkippedReason   = 'Azure is not connected.'
                TestInvestigate = $false
                Severity        = 'Medium'
                Service         = 'Azure'
            }

            $pesterTest = [PSCustomObject]@{
                ExpandedName = $testName
                Result       = 'Skipped'
                ErrorRecord  = @([PSCustomObject]@{ FullyQualifiedErrorId = 'PesterTestSkipped' })
                ScriptBlock  = [scriptblock]::Create('$true | Should -BeTrue')
                Block        = [PSCustomObject]@{ Tag = @('MT.1068'); ExpandedName = 'MT.1068' }
                Duration     = [TimeSpan]::FromSeconds(1)
                Tag          = @('MT.1068')
            }
            $pesterResults = [PSCustomObject]@{
                Tests             = @($pesterTest)
                Containers        = @(
                    [PSCustomObject]@{
                        Blocks = @([PSCustomObject]@{ Name = 'MT.1068'; Result = 'Skipped'; Tag = @('MT.1068') })
                    }
                )
                Result            = 'Skipped'
                ExecutedAt        = [DateTime]::UtcNow
                Duration          = [TimeSpan]::FromSeconds(1)
                UserDuration      = [TimeSpan]::FromSeconds(1)
                DiscoveryDuration = [TimeSpan]::Zero
                FrameworkDuration = [TimeSpan]::Zero
            }

            $result = ConvertTo-MtMaesterResult -PesterResults $pesterResults

            $result.Tests[0].Result | Should -Be 'Skipped'
            $result.ErrorCount | Should -Be 0 -Because 'a skip is not a crash'
        }
    }

    It 'Does not query PowerShell Gallery when version checks are skipped' {
        InModuleScope Maester {
            $pesterResults = [PSCustomObject]@{
                Tests             = @()
                Containers        = @()
                Result            = 'Passed'
                ExecutedAt        = [DateTime]::UtcNow
                Duration          = [TimeSpan]::Zero
                UserDuration      = [TimeSpan]::Zero
                DiscoveryDuration = [TimeSpan]::Zero
                FrameworkDuration = [TimeSpan]::Zero
            }

            $result = ConvertTo-MtMaesterResult -PesterResults $pesterResults -SkipVersionCheck

            $result.LatestVersion | Should -Be 'Unknown'
        }

        Should -Invoke Get-MtLatestModuleVersion -ModuleName Maester -Exactly 0
    }

    It 'Does not warn about malformed names for filtered NotRun tests' {
        $testName = 'Should pass all rules'
        $pesterResults = Get-PesterResultsFixture -TestName $testName -Result 'NotRun'
        InModuleScope Maester -Parameters @{ TestName = $testName; PesterResults = $pesterResults } {
            $warnings = @()
            $result = ConvertTo-MtMaesterResult -PesterResults $PesterResults -WarningVariable warnings -WarningAction SilentlyContinue

            $warnings | Should -BeNullOrEmpty
            $result.Tests | Should -HaveCount 1
            $result.Tests[0].Id | Should -Be $TestName
            $result.Tests[0].Title | Should -Be $TestName
            $result.Tests[0].Result | Should -Be 'NotRun'
            $result.NotRunCount | Should -Be 1
        }
    }

    It 'Warns about malformed names for executed tests' {
        $pesterResults = Get-PesterResultsFixture -TestName 'Should pass all rules' -Result 'Passed'
        InModuleScope Maester -Parameters @{ PesterResults = $pesterResults } {
            $warnings = @()
            $result = ConvertTo-MtMaesterResult -PesterResults $PesterResults -WarningVariable warnings -WarningAction SilentlyContinue

            $warnings | Should -HaveCount 1
            $warnings[0].Message | Should -Match "Test name does not contain a ':' character"
            $result.Tests | Should -HaveCount 1
            $result.Tests[0].Result | Should -Be 'Passed'
            $result.PassedCount | Should -Be 1
        }
    }

    It 'Keeps the results when the tenant name cannot be read' {
        Mock Test-MtConnection -ModuleName Maester { $Service -eq 'Graph' }
        Mock Get-MgContext -ModuleName Maester { [PSCustomObject]@{ TenantId = 'tenant-1' } }
        Mock Invoke-MgGraphRequest -ModuleName Maester { throw [System.Threading.Tasks.TaskCanceledException]::new('HttpClient.Timeout') }
        Mock Invoke-MtGraphRequest -ModuleName Maester { throw [System.Threading.Tasks.TaskCanceledException]::new('HttpClient.Timeout') }
        $pesterResults = Get-PesterResultsFixture -TestName 'MT.1068: Finished' -Result 'Passed'
        InModuleScope Maester -Parameters @{ PesterResults = $pesterResults } {
            $warnings = @()
            $result = ConvertTo-MtMaesterResult -PesterResults $PesterResults -WarningVariable warnings -WarningAction SilentlyContinue

            $warnings | Should -HaveCount 1
            $warnings[0].Message | Should -Match 'Could not read the tenant name'
            $result.TenantName | Should -BeNullOrEmpty
            $result.TenantId | Should -Be 'tenant-1'
            $result.PassedCount | Should -Be 1
        }
    }
}
