Describe 'SOC Operations & SOC-CMM pack' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force -WarningAction SilentlyContinue
        $script:PackRoot = (Resolve-Path "$PSScriptRoot/../../../packs/soc-cmm").Path
        $script:StandInCommands = @(
            'Invoke-MtAzureResourceGraphRequest'
            'Invoke-MtAzureRequest'
            'Invoke-MtGraphRequest'
            'Get-AzAccessToken'
            'Invoke-RestMethod'
        )

        function Set-SocStandIn {
            param(
                [Parameter(Mandatory)]
                [string] $Name,

                [Parameter(Mandatory)]
                [scriptblock] $ScriptBlock
            )
            Set-Item -Path "function:global:$Name" -Value $ScriptBlock
        }

        function Clear-SocStandIn {
            foreach ($name in $script:StandInCommands) {
                Get-Item -Path "function:global:$name" -ErrorAction SilentlyContinue |
                    Where-Object { -not $_.Module } |
                    Remove-Item -ErrorAction SilentlyContinue
            }
        }

        function Invoke-SocPackTest {
            param(
                [Parameter(Mandatory)]
                [string[]] $Id,

                [hashtable] $Setting = @{}
            )

            $globalSettings = @{}
            foreach ($key in $Setting.Keys) { $globalSettings[$key] = $Setting[$key] }
            $config = [pscustomobject]@{
                GlobalSettings = [pscustomobject]$globalSettings
                Environment    = [pscustomobject]@{ Enforce = [pscustomobject]@{ Service = $false } }
            }
            @(Invoke-MtTest -Path $script:PackRoot -Id $Id -Config $config)
        }

        function Get-SocAttachment {
            InModuleScope Maester {
                @($__MtSession.ReportAttachments | Where-Object { $_ -and $_.Name -eq 'SOC-CMM & Weekly Metrics' })
            }
        }

        function Clear-SocAttachment {
            InModuleScope Maester { $__MtSession.ReportAttachments = $null }
        }

        function New-LogAnalyticsTableResponse {
            param(
                [string[]] $Columns,
                [object[][]] $Rows
            )
            [pscustomobject]@{
                tables = @(
                    [pscustomobject]@{
                        name    = 'PrimaryResult'
                        columns = @($Columns | ForEach-Object { [pscustomobject]@{ name = $_; type = 'string' } })
                        rows    = $Rows
                    }
                )
            }
        }

        function New-ValidAttestationFile {
            param(
                [string] $Path,
                [string] $ReviewDate = ([datetime]::UtcNow.AddDays(-10).ToString('yyyy-MM-dd')),
                [double] $Score = 3.5
            )

            $doc = [ordered]@{
                schemaVersion = '1.0'
                organization  = 'Contoso SOC'
                controls      = @(
                    [ordered]@{ id = 'CMM.BUS.01'; domain = 'Business'; aspect = 'Charter'; title = 'Charter approved'; score = $Score; owner = 'SOC Mgr'; lastReviewed = $ReviewDate; evidenceUrl = 'https://contoso.example/charter' }
                    [ordered]@{ id = 'CMM.PPL.01'; domain = 'People'; aspect = 'Training'; title = 'SC-200 skills'; score = $Score; owner = 'SecOps Lead'; lastReviewed = $ReviewDate; evidenceUrl = 'https://contoso.example/skills' }
                    [ordered]@{ id = 'CMM.PRC.01'; domain = 'Process'; aspect = 'Runbooks'; title = 'IR playbooks'; score = $Score; owner = 'IR Lead'; lastReviewed = $ReviewDate; evidenceUrl = 'https://contoso.example/runbooks' }
                )
            }
            $doc | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $Path -Encoding utf8NoBOM
        }

        $script:HealthyWorkspaceRow = [pscustomobject]@{
            id              = '/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-soc/providers/Microsoft.OperationalInsights/workspaces/law-soc'
            subscriptionId  = '11111111-1111-1111-1111-111111111111'
            resourceGroup   = 'rg-soc'
            name            = 'law-soc'
            location        = 'australiaeast'
            customerId      = '22222222-2222-2222-2222-222222222222'
            retentionInDays = 90
        }

        $script:FreshUtc = [datetime]::UtcNow.AddHours(-2).ToString('o')
    }

    AfterEach {
        Clear-SocStandIn
    }

    Context 'pack manifest, catalog, and security scan' {
        It 'passes Test-MtPack -Official with Low risk and zero errors, warnings, or findings' {
            $result = Test-MtPack -Path $script:PackRoot -Official
            $result.IsValid | Should -BeTrue -Because (@($result.Errors | ForEach-Object Message) -join '; ')
            $result.Errors | Should -BeNullOrEmpty
            $result.Warnings | Should -BeNullOrEmpty
            $result.Findings | Should -BeNullOrEmpty
            $result.Risk | Should -Be 'Low'
            $result.Id | Should -Be 'maester.soc-cmm'
            $result.TestIds.Count | Should -Be 15
            $result.TestIds | Should -Contain 'SOC.1001'
            $result.TestIds | Should -Contain 'SOC.2001'
            $result.TestIds | Should -Contain 'SOC.3004'
        }

        It 'has a valid manifest, guide, and catalog matching Maester taxonomy and ATT&CK' {
            $read = InModuleScope Maester -Parameters @{ Path = $script:PackRoot } {
                param($Path)
                Read-MtPackManifest -Path $Path -Official
            }
            $read.Errors | Should -BeNullOrEmpty
            $read.Warnings | Should -BeNullOrEmpty
            $read.Manifest.Code | Should -Be 'SOC'
            $read.Manifest.EnabledByDefault | Should -BeFalse
            $read.Manifest.Uses.GraphScopes | Should -Be @($read.Manifest.Uses.GraphScopes | Sort-Object -Unique)

            $catalog = Get-Content -LiteralPath (Join-Path $script:PackRoot 'catalog.json') -Raw | ConvertFrom-Json
            $catalog.Tests.Count | Should -Be 15
            @($catalog.Tests | Where-Object { [string]::IsNullOrWhiteSpace($_.Description) -or [string]::IsNullOrWhiteSpace($_.Remediation) }) | Should -BeNullOrEmpty

            $problems = InModuleScope Maester -Parameters @{ Tests = $catalog.Tests } {
                param($Tests)
                $taxonomy = Get-MtTaxonomy
                foreach ($t in $Tests) {
                    $features = $null
                    if (-not $taxonomy.Lookup.Product.ContainsKey([string]$t.Product)) { "$($t.Id) unknown product $($t.Product)"; continue }
                    if (-not ($taxonomy.Lookup.Feature.TryGetValue([string]$t.Product, [ref]$features) -and $features.ContainsKey([string]$t.Feature))) { "$($t.Id) unknown feature $($t.Feature)" }
                    if (-not $taxonomy.Lookup.Area.ContainsKey([string]$t.Area)) { "$($t.Id) unknown area $($t.Area)" }
                    foreach ($p in Get-MtAttackTechniqueProblem -Mitre @($t.Mitre)) { "$($t.Id): $p" }
                }
            }
            @($problems) | Should -BeNullOrEmpty
        }
    }

    Context 'Pillar 1 — Microsoft Sentinel and Defender checks' {
        BeforeEach {
            $ws = $script:HealthyWorkspaceRow
            Set-SocStandIn -Name 'Invoke-MtAzureResourceGraphRequest' -ScriptBlock { param($Query) $ws }.GetNewClosure()
            Set-SocStandIn -Name 'Get-AzAccessToken' -ScriptBlock { param($ResourceUrl) [pscustomobject]@{ Token = 'fake-log-analytics-token' } }
        }

        It 'SOC.1001 passes when all required Sentinel tables ingested recently and fails when a table is missing' {
            $passPayload = New-LogAnalyticsTableResponse -Columns @('DataType', 'LastSeen', 'VolumeGB') -Rows @(
                @('SigninLogs', $script:FreshUtc, 4.2),
                @('AuditLogs', $script:FreshUtc, 1.8),
                @('SecurityAlert', $script:FreshUtc, 0.5),
                @('SecurityIncident', $script:FreshUtc, 0.2),
                @('AzureActivity', $script:FreshUtc, 1.1)
            )
            Set-SocStandIn -Name 'Invoke-RestMethod' -ScriptBlock { $passPayload }.GetNewClosure()
            $passRow = (Invoke-SocPackTest -Id 'SOC.1001')[0]
            $passRow.Result | Should -Be 'Passed'
            $passRow.ResultDetail.TestResult | Should -Match 'Well done'

            $failPayload = New-LogAnalyticsTableResponse -Columns @('DataType', 'LastSeen', 'VolumeGB') -Rows @(
                , @('SigninLogs', $script:FreshUtc, 4.2)
            )
            Set-SocStandIn -Name 'Invoke-RestMethod' -ScriptBlock { $failPayload }.GetNewClosure()
            $failRow = (Invoke-SocPackTest -Id 'SOC.1001')[0]
            $failRow.Result | Should -Be 'Failed'
            $failRow.ResultDetail.TestResult | Should -Match 'AuditLogs'
        }

        It 'SOC.1002 passes when interactive retention is >= 90 days and fails when below 90 days' {
            $passRow = (Invoke-SocPackTest -Id 'SOC.1002')[0]
            $passRow.Result | Should -Be 'Passed'

            $shortWs = $script:HealthyWorkspaceRow.PSObject.Copy()
            $shortWs.retentionInDays = 30
            Set-SocStandIn -Name 'Invoke-MtAzureResourceGraphRequest' -ScriptBlock { param($Query) $shortWs }.GetNewClosure()
            $failRow = (Invoke-SocPackTest -Id 'SOC.1002')[0]
            $failRow.Result | Should -Be 'Failed'
            $failRow.ResultDetail.TestResult | Should -Match '30 days'
        }

        It 'SOC.1003 validates Sentinel analytics rules and MITRE ATT&CK tactic coverage' {
            $goodRules = [pscustomobject]@{
                value = @(
                    [pscustomobject]@{ kind = 'Scheduled'; properties = [pscustomobject]@{ enabled = $true; tactics = @('InitialAccess', 'Execution', 'Persistence') } }
                    [pscustomobject]@{ kind = 'NRT'; properties = [pscustomobject]@{ enabled = $true; tactics = @('PrivilegeEscalation', 'DefenseEvasion', 'CredentialAccess') } }
                )
            }
            Set-SocStandIn -Name 'Invoke-MtAzureRequest' -ScriptBlock { $goodRules }.GetNewClosure()
            (Invoke-SocPackTest -Id 'SOC.1003')[0].Result | Should -Be 'Passed'

            $weakRules = [pscustomobject]@{
                value = @(
                    [pscustomobject]@{ kind = 'Scheduled'; properties = [pscustomobject]@{ enabled = $true; tactics = @('InitialAccess') } }
                )
            }
            Set-SocStandIn -Name 'Invoke-MtAzureRequest' -ScriptBlock { $weakRules }.GetNewClosure()
            (Invoke-SocPackTest -Id 'SOC.1003')[0].Result | Should -Be 'Failed'
        }

        It 'SOC.1004 validates Sentinel automation rules and SOAR playbooks' {
            $goodAuto = [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        properties = [pscustomobject]@{
                            triggeringLogic = [pscustomobject]@{ isEnabled = $true }
                            actions         = @([pscustomobject]@{ actionType = 'RunPlaybook' })
                        }
                    }
                )
            }
            Set-SocStandIn -Name 'Invoke-MtAzureRequest' -ScriptBlock { $goodAuto }.GetNewClosure()
            (Invoke-SocPackTest -Id 'SOC.1004')[0].Result | Should -Be 'Passed'

            $emptyAuto = [pscustomobject]@{ value = @() }
            Set-SocStandIn -Name 'Invoke-MtAzureRequest' -ScriptBlock { $emptyAuto }.GetNewClosure()
            (Invoke-SocPackTest -Id 'SOC.1004')[0].Result | Should -Be 'Failed'
        }

        It 'SOC.1005 validates Sentinel UEBA and Threat Intelligence connectors' {
            Set-SocStandIn -Name 'Invoke-MtAzureRequest' -ScriptBlock {
                param($RelativeUri)
                if ($RelativeUri -like '*/settings') {
                    return [pscustomobject]@{ value = @([pscustomobject]@{ kind = 'Ueba'; properties = [pscustomobject]@{ dataSources = @('AuditLogs', 'SigninLogs') } }) }
                }
                return [pscustomobject]@{ value = @([pscustomobject]@{ kind = 'ThreatIntelligence'; properties = [pscustomobject]@{ dataTypes = [pscustomobject]@{ indicators = [pscustomobject]@{ state = 'Enabled' } } } }) }
            }
            (Invoke-SocPackTest -Id 'SOC.1005')[0].Result | Should -Be 'Passed'
        }

        It 'SOC.1006 validates Sentinel Repositories source control connections' {
            $repoResp = [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        name       = 'soc-repo'
                        properties = [pscustomobject]@{
                            displayName        = 'Sentinel Detections'
                            repoType           = 'GitHub'
                            repository         = [pscustomobject]@{ branch = 'main' }
                            lastDeploymentInfo = [pscustomobject]@{ deploymentState = 'Succeeded' }
                        }
                    }
                )
            }
            Set-SocStandIn -Name 'Invoke-MtAzureRequest' -ScriptBlock { $repoResp }.GetNewClosure()
            (Invoke-SocPackTest -Id 'SOC.1006')[0].Result | Should -Be 'Passed'
        }

        It 'SOC.1007 validates Defender XDR bi-directional incident sync with Sentinel' {
            $connResp = [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        kind       = 'MicrosoftThreatProtection'
                        properties = [pscustomobject]@{
                            dataTypes = [pscustomobject]@{
                                incidents = [pscustomobject]@{ state = 'Enabled' }
                            }
                        }
                    }
                )
            }
            Set-SocStandIn -Name 'Invoke-MtAzureRequest' -ScriptBlock { $connResp }.GetNewClosure()
            Set-SocStandIn -Name 'Invoke-MtGraphRequest' -ScriptBlock { @([pscustomobject]@{ id = '1'; status = 'active' }) }
            (Invoke-SocPackTest -Id 'SOC.1007')[0].Result | Should -Be 'Passed'
        }

        It 'SOC.1008 validates core Microsoft Defender for Cloud workload protection plans' {
            $allStd = [pscustomobject]@{
                value = @(
                    [pscustomobject]@{ name = 'CloudPosture'; properties = [pscustomobject]@{ pricingTier = 'Standard' } }
                    [pscustomobject]@{ name = 'Arm'; properties = [pscustomobject]@{ pricingTier = 'Standard' } }
                    [pscustomobject]@{ name = 'KeyVaults'; properties = [pscustomobject]@{ pricingTier = 'Standard' } }
                    [pscustomobject]@{ name = 'StorageAccounts'; properties = [pscustomobject]@{ pricingTier = 'Standard' } }
                    [pscustomobject]@{ name = 'VirtualMachines'; properties = [pscustomobject]@{ pricingTier = 'Standard' } }
                )
            }
            Set-SocStandIn -Name 'Invoke-MtAzureRequest' -ScriptBlock { $allStd }.GetNewClosure()
            (Invoke-SocPackTest -Id 'SOC.1008')[0].Result | Should -Be 'Passed'

            $freeOnly = [pscustomobject]@{
                value = @(
                    [pscustomobject]@{ name = 'CloudPosture'; properties = [pscustomobject]@{ pricingTier = 'Free' } }
                )
            }
            Set-SocStandIn -Name 'Invoke-MtAzureRequest' -ScriptBlock { $freeOnly }.GetNewClosure()
            (Invoke-SocPackTest -Id 'SOC.1008')[0].Result | Should -Be 'Failed'
        }
    }

    Context 'Pillar 2 — Week-over-week log volume, alerts, and incident hygiene' {
        BeforeEach {
            $ws = $script:HealthyWorkspaceRow
            Set-SocStandIn -Name 'Invoke-MtAzureResourceGraphRequest' -ScriptBlock { param($Query) $ws }.GetNewClosure()
            Set-SocStandIn -Name 'Get-AzAccessToken' -ScriptBlock { param($ResourceUrl) [pscustomobject]@{ Token = 'fake-log-analytics-token' } }
        }

        It 'SOC.2001 passes on stable WoW log volume, writes weekly history, and fails on collector drop or spike' {
            $historyDir = Join-Path $TestDrive 'soc-history-logs'
            $stablePayload = New-LogAnalyticsTableResponse -Columns @('DataType', 'ThisWeekGB', 'LastWeekGB', 'ThisWeekEntries', 'LastWeekEntries') -Rows @(
                @('SigninLogs', 12.5, 11.8, 168, 168),
                @('SecurityEvent', 25.0, 24.0, 168, 168)
            )
            Set-SocStandIn -Name 'Invoke-RestMethod' -ScriptBlock { $stablePayload }.GetNewClosure()
            $passRow = (Invoke-SocPackTest -Id 'SOC.2001' -Setting @{ 'SocCmm.HistoryPath' = $historyDir })[0]
            $passRow.Result | Should -Be 'Passed'
            $passRow.ResultDetail.TestResult | Should -Match '37.5 GB'
            @(Get-ChildItem -LiteralPath $historyDir -Filter 'soc-snapshot-*.json').Count | Should -Be 1

            $dropPayload = New-LogAnalyticsTableResponse -Columns @('DataType', 'ThisWeekGB', 'LastWeekGB', 'ThisWeekEntries', 'LastWeekEntries') -Rows @(
                , @('SigninLogs', 5.0, 20.0, 80, 168)
            )
            Set-SocStandIn -Name 'Invoke-RestMethod' -ScriptBlock { $dropPayload }.GetNewClosure()
            $dropRow = (Invoke-SocPackTest -Id 'SOC.2001')[0]
            $dropRow.Result | Should -Be 'Failed'
            $dropRow.ResultDetail.TestResult | Should -Match 'dropped'

            $spikePayload = New-LogAnalyticsTableResponse -Columns @('DataType', 'ThisWeekGB', 'LastWeekGB', 'ThisWeekEntries', 'LastWeekEntries') -Rows @(
                , @('SigninLogs', 40.0, 15.0, 168, 168)
            )
            Set-SocStandIn -Name 'Invoke-RestMethod' -ScriptBlock { $spikePayload }.GetNewClosure()
            $spikeRow = (Invoke-SocPackTest -Id 'SOC.2001')[0]
            $spikeRow.Result | Should -Be 'Failed'
            $spikeRow.ResultDetail.TestResult | Should -Match 'spiked'
        }

        It 'SOC.2002 and SOC.2003 evaluate WoW alert counts, FPR, MTTA/MTTR, hygiene, and automation rate' {
            $goodAlerts = New-LogAnalyticsTableResponse -Columns @(
                'Period', 'TotalAlerts', 'HighAlerts', 'TotalIncidents', 'HighIncidents',
                'ClosedIncidents', 'OpenBacklog', 'TruePositives', 'BenignPositives', 'FalsePositives',
                'ClassifiedClosed', 'OwnedIncidents', 'AutomatedIncidents',
                'MedianMttaMinutes', 'HighMedianMttaMinutes', 'MedianMttrMinutes'
            ) -Rows @(
                @('ThisWeek', 142, 12, 40, 6, 36, 4, 14, 16, 6, 35, 38, 12, 11.5, 14.0, 48.0),
                @('LastWeek', 130, 10, 38, 5, 35, 3, 12, 15, 8, 34, 36, 10, 13.0, 18.0, 52.0)
            )
            Set-SocStandIn -Name 'Invoke-RestMethod' -ScriptBlock { $goodAlerts }.GetNewClosure()

            $rows = Invoke-SocPackTest -Id @('SOC.2002', 'SOC.2003')
            ($rows | Where-Object Id -eq 'SOC.2002').Result | Should -Be 'Passed'
            ($rows | Where-Object Id -eq 'SOC.2002').ResultDetail.TestResult | Should -Match '142'
            ($rows | Where-Object Id -eq 'SOC.2003').Result | Should -Be 'Passed'

            $noisyAlerts = New-LogAnalyticsTableResponse -Columns @(
                'Period', 'TotalAlerts', 'HighAlerts', 'TotalIncidents', 'HighIncidents',
                'ClosedIncidents', 'OpenBacklog', 'TruePositives', 'BenignPositives', 'FalsePositives',
                'ClassifiedClosed', 'OwnedIncidents', 'AutomatedIncidents',
                'MedianMttaMinutes', 'HighMedianMttaMinutes', 'MedianMttrMinutes'
            ) -Rows @(
                , @('ThisWeek', 200, 10, 50, 5, 40, 10, 5, 5, 30, 30, 35, 2, 20.0, 45.0, 90.0)
            )
            Set-SocStandIn -Name 'Invoke-RestMethod' -ScriptBlock { $noisyAlerts }.GetNewClosure()
            $failRows = Invoke-SocPackTest -Id @('SOC.2002', 'SOC.2003')
            ($failRows | Where-Object Id -eq 'SOC.2002').Result | Should -Be 'Failed'
            ($failRows | Where-Object Id -eq 'SOC.2003').Result | Should -Be 'Failed'
        }
    }

    Context 'Pillar 3 — SOC-CMM attestations, five-domain scorecard, and embedded dashboard' {
        It 'SOC.3001-3003 skip cleanly when SocCmm.AttestationPath is unset, pass when fresh, and fail when stale' {
            $skipRow = (Invoke-SocPackTest -Id 'SOC.3001')[0]
            $skipRow.Result | Should -Be 'Skipped'

            $freshFile = Join-Path $TestDrive 'attestations-fresh.json'
            New-ValidAttestationFile -Path $freshFile
            $passRows = Invoke-SocPackTest -Id @('SOC.3001', 'SOC.3002', 'SOC.3003') -Setting @{ 'SocCmm.AttestationPath' = $freshFile }
            @($passRows | Where-Object Result -ne 'Passed') | Should -BeNullOrEmpty

            $staleFile = Join-Path $TestDrive 'attestations-stale.json'
            New-ValidAttestationFile -Path $staleFile -ReviewDate '2025-01-01'
            $staleRow = (Invoke-SocPackTest -Id 'SOC.3001' -Setting @{ 'SocCmm.AttestationPath' = $staleFile })[0]
            $staleRow.Result | Should -Be 'Failed'
            $staleRow.ResultDetail.TestResult | Should -Match 'Stale'
        }

        It 'SOC.3004 computes all five SOC-CMM domains and embeds the HTML SOC-CMM & Weekly Metrics dashboard' {
            Clear-SocAttachment
            $attFile = Join-Path $TestDrive 'attestations-rollup.json'
            $historyDir = Join-Path $TestDrive 'soc-history-rollup'
            New-ValidAttestationFile -Path $attFile -Score 3.5

            $ws = $script:HealthyWorkspaceRow
            $alertPayload = New-LogAnalyticsTableResponse -Columns @(
                'Period', 'TotalAlerts', 'HighAlerts', 'TotalIncidents', 'HighIncidents',
                'ClosedIncidents', 'OpenBacklog', 'TruePositives', 'BenignPositives', 'FalsePositives',
                'ClassifiedClosed', 'OwnedIncidents', 'AutomatedIncidents',
                'MedianMttaMinutes', 'HighMedianMttaMinutes', 'MedianMttrMinutes'
            ) -Rows @(
                @('ThisWeek', 120, 8, 30, 4, 28, 2, 12, 12, 4, 27, 29, 10, 10.0, 12.0, 40.0),
                @('LastWeek', 110, 7, 28, 4, 26, 2, 10, 12, 4, 25, 27, 9, 11.0, 15.0, 45.0)
            )
            $logPayload = New-LogAnalyticsTableResponse -Columns @('DataType', 'ThisWeekGB', 'LastWeekGB', 'ThisWeekEntries', 'LastWeekEntries') -Rows @(
                , @('SigninLogs', 15.0, 14.0, 168, 168)
            )

            Set-SocStandIn -Name 'Invoke-MtAzureResourceGraphRequest' -ScriptBlock { param($Query) $ws }.GetNewClosure()
            Set-SocStandIn -Name 'Get-AzAccessToken' -ScriptBlock { param($ResourceUrl) [pscustomobject]@{ Token = 'fake-log-analytics-token' } }
            Set-SocStandIn -Name 'Invoke-RestMethod' -ScriptBlock {
                param($Body)
                if ($Body -match 'SecurityAlert') { return $alertPayload }
                return $logPayload
            }.GetNewClosure()
            Set-SocStandIn -Name 'Invoke-MtAzureRequest' -ScriptBlock {
                param($RelativeUri)
                if ($RelativeUri -like '*/alertRules') {
                    return [pscustomobject]@{
                        value = @(
                            [pscustomobject]@{ kind = 'Scheduled'; properties = [pscustomobject]@{ enabled = $true; tactics = @('InitialAccess', 'Execution', 'Persistence', 'PrivilegeEscalation', 'DefenseEvasion', 'CredentialAccess') } }
                        )
                    }
                }
                if ($RelativeUri -like '*/automationRules') {
                    return [pscustomobject]@{ value = @([pscustomobject]@{ properties = [pscustomobject]@{ triggeringLogic = [pscustomobject]@{ isEnabled = $true }; actions = @([pscustomobject]@{ actionType = 'RunPlaybook' }) } }) }
                }
                if ($RelativeUri -like '*/settings') {
                    return [pscustomobject]@{ value = @([pscustomobject]@{ kind = 'Ueba'; properties = [pscustomobject]@{ dataSources = @('AuditLogs') } }) }
                }
                if ($RelativeUri -like '*/dataConnectors') {
                    return [pscustomobject]@{
                        value = @(
                            [pscustomobject]@{ kind = 'ThreatIntelligence'; properties = [pscustomobject]@{ dataTypes = [pscustomobject]@{ indicators = [pscustomobject]@{ state = 'Enabled' } } } }
                            [pscustomobject]@{ kind = 'MicrosoftThreatProtection'; properties = [pscustomobject]@{ dataTypes = [pscustomobject]@{ incidents = [pscustomobject]@{ state = 'Enabled' } } } }
                        )
                    }
                }
                if ($RelativeUri -like '*/sourceControls') {
                    return [pscustomobject]@{ value = @([pscustomobject]@{ name = 'soc-repo'; properties = [pscustomobject]@{ lastDeploymentInfo = [pscustomobject]@{ deploymentState = 'Succeeded' } } }) }
                }
                if ($RelativeUri -like '*/pricings') {
                    return [pscustomobject]@{
                        value = @(
                            [pscustomobject]@{ name = 'CloudPosture'; properties = [pscustomobject]@{ pricingTier = 'Standard' } }
                            [pscustomobject]@{ name = 'Arm'; properties = [pscustomobject]@{ pricingTier = 'Standard' } }
                            [pscustomobject]@{ name = 'KeyVaults'; properties = [pscustomobject]@{ pricingTier = 'Standard' } }
                            [pscustomobject]@{ name = 'StorageAccounts'; properties = [pscustomobject]@{ pricingTier = 'Standard' } }
                            [pscustomobject]@{ name = 'VirtualMachines'; properties = [pscustomobject]@{ pricingTier = 'Standard' } }
                        )
                    }
                }
                return [pscustomobject]@{ value = @() }
            }

            $row = (Invoke-SocPackTest -Id 'SOC.3004' -Setting @{
                    'SocCmm.AttestationPath' = $attFile
                    'SocCmm.HistoryPath'     = $historyDir
                    'SocCmm.EmbedDashboard'  = $true
                })[0]

            $row.Result | Should -Be 'Passed'
            $row.ResultDetail.TestResult | Should -Match 'Technology'
            $row.ResultDetail.TestResult | Should -Match 'Services'
            $row.ResultDetail.TestResult | Should -Match 'Business'
            $row.ResultDetail.TestResult | Should -Match 'People'
            $row.ResultDetail.TestResult | Should -Match 'Process'

            $attachments = @(Get-SocAttachment)
            $attachments.Count | Should -Be 1
            $attachments[0].ContentType | Should -Be 'text/html'
            @(Get-ChildItem -LiteralPath $historyDir -Filter 'soc-snapshot-*.json').Count | Should -Be 1
        }
    }
}
