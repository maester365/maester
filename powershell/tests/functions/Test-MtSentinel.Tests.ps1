Describe 'Microsoft Sentinel built-in checks (MT.1294-MT.1299)' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force -WarningAction SilentlyContinue

        $script:createdAzStubs = @()
        if (-not (Get-Command 'Invoke-AzRest' -ErrorAction SilentlyContinue)) {
            function global:Invoke-AzRest {
                [CmdletBinding()]
                param([string] $Method, [string] $Path, [string] $Uri, [string] $Payload)
                $null = $PSBoundParameters
            }
            $script:createdAzStubs += 'Invoke-AzRest'
        }
        if (-not (Get-Command 'Get-AzContext' -ErrorAction SilentlyContinue)) {
            New-Item -Path 'function:global:Get-AzContext' -Value { } | Out-Null
            $script:createdAzStubs += 'Get-AzContext'
        }

        function Invoke-SentinelCheck {
            param(
                [Parameter(Mandatory)]
                [string] $Id,

                [hashtable] $Parameter = @{}
            )

            $config = [pscustomobject]@{
                Environment = [pscustomobject]@{ Enforce = [pscustomobject]@{ Service = $false } }
            }
            $splat = @{
                Id     = $Id
                Config = $config
            }
            if ($Parameter.Count -gt 0) { $splat['Parameter'] = $Parameter }
            @(Invoke-MtTest @splat)[0]
        }

        $script:WorkspaceRow = [pscustomobject]@{
            id              = '/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-soc/providers/Microsoft.OperationalInsights/workspaces/law-soc'
            subscriptionId  = '11111111-1111-1111-1111-111111111111'
            resourceGroup   = 'rg-soc'
            name            = 'law-soc'
            location        = 'australiaeast'
            customerId      = '22222222-2222-2222-2222-222222222222'
            retentionInDays = 90
        }
    }

    Context 'metadata discovery' {
        It 'registers <Id> as a valid built-in Preview test' -ForEach @(
            @{ Id = 'MT.1296'; Product = 'azure'; Feature = 'sentinel' }
            @{ Id = 'MT.1297'; Product = 'azure'; Feature = 'sentinel' }
            @{ Id = 'MT.1298'; Product = 'azure'; Feature = 'sentinel' }
            @{ Id = 'MT.1299'; Product = 'azure'; Feature = 'sentinel' }
            @{ Id = 'MT.1294'; Product = 'azure'; Feature = 'sentinel' }
            @{ Id = 'MT.1295'; Product = 'defender'; Feature = 'tenant-settings' }
        ) {
            $t = Get-MtTest -Id $Id
            $t.IsValid | Should -BeTrue
            $t.Errors | Should -BeNullOrEmpty
            $t.Product | Should -Be $Product
            $t.Feature | Should -Be $Feature
            $t.Lifecycle | Should -Be 'Preview'
        }
    }

    Context 'MT.1296 log retention (workspace default and table-level overrides)' {
        It 'skips as NotApplicable when no Sentinel workspace exists' {
            Mock Invoke-MtAzureResourceGraphRequest -ModuleName Maester { @() }
            $row = Invoke-SentinelCheck -Id 'MT.1296'
            $row.Result | Should -Be 'Skipped'
            $row.ReasonCode | Should -Be 'NotApplicable'
        }

        It 'passes when workspace default >= 90d and no security table override is shorter' {
            Mock Invoke-MtAzureResourceGraphRequest -ModuleName Maester { $script:WorkspaceRow }
            Mock Invoke-MtAzureRequest -ModuleName Maester {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{ name = 'AuditLogs'; properties = [pscustomobject]@{ retentionInDays = -1; retentionInDaysAsDefault = $true } }
                    )
                }
            }
            $row = Invoke-SentinelCheck -Id 'MT.1296'
            $row.Result | Should -Be 'Passed'
        }

        It 'fails when a core security table has a table-level retention override shorter than MinimumRetentionDays' {
            Mock Invoke-MtAzureResourceGraphRequest -ModuleName Maester { $script:WorkspaceRow }
            Mock Invoke-MtAzureRequest -ModuleName Maester {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{ name = 'AuditLogs'; properties = [pscustomobject]@{ retentionInDays = 30; retentionInDaysAsDefault = $false } }
                    )
                }
            }
            $row = Invoke-SentinelCheck -Id 'MT.1296'
            $row.Result | Should -Be 'Failed'
            $row.ResultDetail.TestResult | Should -Match 'AuditLogs \(30 days\)'
        }

        It 'skips as unauthorized when table retention pagination returns a partial response with nextLink preserved' {
            Mock Invoke-MtAzureResourceGraphRequest -ModuleName Maester { $script:WorkspaceRow }
            Mock Invoke-MtAzureRequest -ModuleName Maester {
                [pscustomobject]@{
                    value    = @([pscustomobject]@{ name = 'Heartbeat'; properties = [pscustomobject]@{ retentionInDays = -1; retentionInDaysAsDefault = $true } })
                    nextLink = 'https://management.azure.com/page2'
                }
            }
            $row = Invoke-SentinelCheck -Id 'MT.1296'
            $row.Result | Should -Be 'Skipped'
        }
    }

    Context 'MT.1297 analytics rules and ARM nextLink pagination' {
        It 'follows nextLink across pages and counts distinct MITRE tactics on enabled rules only' {
            Clear-MtGraphCache
            Mock Invoke-MtAzureResourceGraphRequest -ModuleName Maester { $script:WorkspaceRow }
            Mock Get-AzContext -ModuleName Maester { [pscustomobject]@{ Environment = [pscustomobject]@{ ResourceManagerUrl = 'https://management.azure.com/' } } }
            Mock Invoke-AzRest -ModuleName Maester {
                if ($Uri -eq 'https://management.azure.com/page2') {
                    $body = [pscustomobject]@{
                        value = @(
                            [pscustomobject]@{ kind = 'NRT'; properties = [pscustomobject]@{ enabled = $true; tactics = @('PrivilegeEscalation', 'DefenseEvasion', 'CredentialAccess') } }
                        )
                    } | ConvertTo-Json -Depth 10
                    return [pscustomobject]@{ StatusCode = 200; Content = $body }
                }
                $body = [pscustomobject]@{
                    value    = @(
                        [pscustomobject]@{ kind = 'Scheduled'; properties = [pscustomobject]@{ enabled = $true; tactics = @('InitialAccess', 'Execution', 'Persistence') } }
                        [pscustomobject]@{ kind = 'Scheduled'; properties = [pscustomobject]@{ enabled = $false; tactics = @('Exfiltration') } }
                    )
                    nextLink = 'https://management.azure.com/page2'
                } | ConvertTo-Json -Depth 10
                [pscustomobject]@{ StatusCode = 200; Content = $body }
            }

            $row = Invoke-SentinelCheck -Id 'MT.1297'
            $row.Result | Should -Be 'Passed'
            Should -Invoke Invoke-AzRest -ModuleName Maester -Times 2 -Exactly -ParameterFilter {
                $Path -like '*alertRules*' -or "$Uri" -eq 'https://management.azure.com/page2'
            }
        }

        It 'fails when enabled analytics rules cover fewer than MinimumMitreTactics' {
            Mock Invoke-MtAzureResourceGraphRequest -ModuleName Maester { $script:WorkspaceRow }
            Mock Invoke-MtAzureRequest -ModuleName Maester {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{ kind = 'Scheduled'; properties = [pscustomobject]@{ enabled = $true; tactics = @('InitialAccess') } }
                    )
                }
            }
            $row = Invoke-SentinelCheck -Id 'MT.1297'
            $row.Result | Should -Be 'Failed'
        }
    }

    Context 'MT.1298 automation rules' {
        It 'passes when an enabled automation rule exists and fails on empty rule list' {
            Mock Invoke-MtAzureResourceGraphRequest -ModuleName Maester { $script:WorkspaceRow }
            Mock Invoke-MtAzureRequest -ModuleName Maester {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            properties = [pscustomobject]@{
                                triggeringLogic = [pscustomobject]@{ isEnabled = $true }
                                actions         = @([pscustomobject]@{ actionType = 'RunPlaybook' })
                            }
                        }
                    )
                }
            }
            (Invoke-SentinelCheck -Id 'MT.1298').Result | Should -Be 'Passed'

            Mock Invoke-MtAzureRequest -ModuleName Maester { [pscustomobject]@{ value = @() } }
            (Invoke-SentinelCheck -Id 'MT.1298').Result | Should -Be 'Failed'
        }
    }

    Context 'MT.1299 UEBA and Threat Intelligence' {
        It 'passes when both UEBA and TI connectors are enabled and skips when either request is unauthorized' {
            Mock Invoke-MtAzureResourceGraphRequest -ModuleName Maester { $script:WorkspaceRow }
            Mock Invoke-MtAzureRequest -ModuleName Maester {
                param($RelativeUri)
                if ($RelativeUri -like '*/settings') {
                    return [pscustomobject]@{ value = @([pscustomobject]@{ kind = 'Ueba'; properties = [pscustomobject]@{ dataSources = @('AuditLogs', 'SigninLogs') } }) }
                }
                return [pscustomobject]@{ value = @([pscustomobject]@{ kind = 'ThreatIntelligence'; properties = [pscustomobject]@{ dataTypes = [pscustomobject]@{ indicators = [pscustomobject]@{ state = 'Enabled' } } } }) }
            }
            (Invoke-SentinelCheck -Id 'MT.1299').Result | Should -Be 'Passed'

            Mock Invoke-MtAzureRequest -ModuleName Maester {
                param($RelativeUri)
                if ($RelativeUri -like '*/settings') { return [pscustomobject]@{ value = @() } }
                return $null
            }
            $skipRow = Invoke-SentinelCheck -Id 'MT.1299'
            $skipRow.Result | Should -Be 'Skipped'
            $skipRow.ReasonCode | Should -Be 'TestSkipped'
        }
    }

    Context 'MT.1294 Sentinel repositories deployment health' {
        It 'passes on Completed/Success, fails on Completed/Failed, and errors on ARM error responses' {
            Mock Invoke-MtAzureResourceGraphRequest -ModuleName Maester { $script:WorkspaceRow }
            Mock Invoke-MtAzureRequest -ModuleName Maester {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            name       = 'soc-repo'
                            properties = [pscustomobject]@{
                                displayName        = 'Detections'
                                repoType           = 'GitHub'
                                lastDeploymentInfo = [pscustomobject]@{
                                    deployment = [pscustomobject]@{ deploymentState = 'Completed'; deploymentResult = 'Success' }
                                }
                            }
                        }
                    )
                }
            }
            (Invoke-SentinelCheck -Id 'MT.1294').Result | Should -Be 'Passed'

            Mock Invoke-MtAzureRequest -ModuleName Maester {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            name       = 'soc-repo'
                            properties = [pscustomobject]@{
                                displayName        = 'Detections'
                                repoType           = 'GitHub'
                                lastDeploymentInfo = [pscustomobject]@{
                                    deployment = [pscustomobject]@{ deploymentState = 'Completed'; deploymentResult = 'Failed' }
                                }
                            }
                        }
                    )
                }
            }
            (Invoke-SentinelCheck -Id 'MT.1294').Result | Should -Be 'Failed'

            Mock Invoke-MtAzureRequest -ModuleName Maester {
                [pscustomobject]@{ error = [pscustomobject]@{ code = 'TooManyRequests'; message = 'Throttled' } }
            }
            (Invoke-SentinelCheck -Id 'MT.1294').Result | Should -Be 'Error'
        }
    }

    Context 'MT.1295 Defender XDR incident synchronization' {
        It 'passes when MicrosoftThreatProtection incidents sync is enabled and fails when disabled' {
            Mock Invoke-MtAzureResourceGraphRequest -ModuleName Maester { $script:WorkspaceRow }
            Mock Invoke-MtAzureRequest -ModuleName Maester {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            kind       = 'MicrosoftThreatProtection'
                            properties = [pscustomobject]@{
                                dataTypes = [pscustomobject]@{ incidents = [pscustomobject]@{ state = 'Enabled' } }
                            }
                        }
                    )
                }
            }
            (Invoke-SentinelCheck -Id 'MT.1295').Result | Should -Be 'Passed'

            Mock Invoke-MtAzureRequest -ModuleName Maester { [pscustomobject]@{ value = @() } }
            (Invoke-SentinelCheck -Id 'MT.1295').Result | Should -Be 'Failed'
        }
    }

    AfterAll {
        foreach ($cmd in $script:createdAzStubs) {
            Remove-Item -Path "function:global:$cmd" -ErrorAction SilentlyContinue
        }
    }
}
