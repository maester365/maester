function Test-MtSocCmmMaturitySummary {
    <#
    .SYNOPSIS
    Computes a five-domain SOC-CMM maturity scorecard combining automated Sentinel/Defender signals and attestations.

    .DESCRIPTION
    Evaluates Technology, Services, and Process technical signals from Microsoft Sentinel and Defender alongside
    attested Business, People, and Process controls, renders a 0.0-5.0 SOC-CMM domain maturity table, persists
    weekly history when SocCmm.HistoryPath is set, and embeds the HTML SOC-CMM & Weekly Metrics dashboard.
    #>
    [MaesterTest(
        Id                 = 'SOC.3004',
        Title              = 'SOC-CMM maturity meets target level across evaluated domains.',
        Product            = 'azure',
        RelatedProduct     = 'defender',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'Tenant',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'None',
        Service            = ('Azure', 'Graph'),
        Permission         = ('Azure:Role:Log Analytics Reader', 'Azure:Role:Microsoft Sentinel Reader', 'Azure:Role:Security Reader', 'Graph:Scope:SecurityIncident.Read.All'),
        Tag                = ('SOC-CMM', 'WeeklyMetrics'),
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $workspace = Get-MtSocWorkspace
    if (-not $workspace) {
        Add-MtTestResultDetail -Result 'No Microsoft Sentinel workspace was discovered or configured, so automated SOC-CMM Technology and Services scores could not be calculated.'
        return $false
    }

    $targetLevel = [int](Get-MtSetting -Name 'SocCmm.TargetMaturityLevel' -Default 3)
    $minRetention = [int](Get-MtSetting -Name 'SocCmm.MinRetentionDays' -Default 90)
    $minTactics = [int](Get-MtSetting -Name 'SocCmm.MinMitreTactics' -Default 6)
    $maxFpr = [int](Get-MtSetting -Name 'SocCmm.MaxFalsePositivePct' -Default 35)
    $maxHighMtta = [int](Get-MtSetting -Name 'SocCmm.MaxHighSeverityMttaMinutes' -Default 30)
    $minClassified = [int](Get-MtSetting -Name 'SocCmm.MinIncidentClassifiedPct' -Default 90)
    $minAutoRate = [int](Get-MtSetting -Name 'SocCmm.MinAutomationRatePct' -Default 10)

    # Gather live Sentinel, Defender, and weekly operational metrics.
    $logMetrics = Get-MtSocLogVolumeMetric -WorkspaceId $workspace.WorkspaceId
    $alertMetrics = Get-MtSocAlertMetric -WorkspaceId $workspace.WorkspaceId
    $alertRules = @(Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'alertRules')
    $automationRules = @(Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'automationRules')
    $connectors = @(Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'dataConnectors')
    $settings = @(Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'settings')
    $repos = @(Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'sourceControls')

    # Technology automated score (0-5): 1 point each for active ingestion, retention >= min, analytics+MITRE, SOAR rules, TI+UEBA.
    $techChecks = [ordered]@{
        Ingestion  = ($logMetrics.ThisWeekGB -gt 0)
        Retention  = ($null -ne $workspace.RetentionInDays -and $workspace.RetentionInDays -ge $minRetention)
        Analytics  = $(
            $enabled = @($alertRules | Where-Object { $_.properties -and $_.properties.enabled -eq $true })
            $tactics = @($enabled | ForEach-Object { $_.properties.tactics } | Where-Object { $_ } | Sort-Object -Unique)
            ($enabled.Count -gt 0 -and $tactics.Count -ge $minTactics)
        )
        Automation = (@($automationRules | Where-Object { $_.properties -and $_.properties.triggeringLogic -and $_.properties.triggeringLogic.isEnabled -eq $true }).Count -gt 0)
        TiAndUeba  = $(
            $ueba = @($settings | Where-Object { $_.kind -eq 'Ueba' -and $_.properties -and @($_.properties.dataSources).Count -gt 0 }).Count -gt 0
            $ti = @($connectors | Where-Object { $_.kind -match 'ThreatIntelligence' -and $_.properties -and $_.properties.dataTypes -and (@($_.properties.dataTypes.PSObject.Properties.Value | Where-Object { $_.state -eq 'Enabled' }).Count -gt 0) }).Count -gt 0
            $ueba -and $ti
        )
    }
    $techPassed = @($techChecks.Values | Where-Object { $_ }).Count
    $techScore = [math]::Round(($techPassed / [double]$techChecks.Count) * 5.0, 2)

    # Services automated score (0-5): Defender XDR sync, Defender for Cloud plans, FPR SLA, High MTTA SLA, automation participation.
    $xdrSynced = @($connectors | Where-Object {
            $_.kind -in @('MicrosoftThreatProtection', 'MicrosoftDefenderXDR') -and
            $_.properties -and $_.properties.dataTypes -and
            $_.properties.dataTypes.PSObject.Properties['incidents'] -and
            $_.properties.dataTypes.incidents.state -eq 'Enabled'
        }).Count -gt 0

    $pricingResp = Invoke-MtAzureRequest -RelativeUri "subscriptions/$($workspace.SubscriptionId)/providers/Microsoft.Security/pricings" -ApiVersion '2024-01-01'
    $pricings = @($(if ($pricingResp -and $pricingResp.PSObject.Properties['value']) { $pricingResp.value } elseif ($pricingResp) { $pricingResp }))
    $corePlans = @('CloudPosture', 'Arm', 'KeyVaults', 'StorageAccounts', 'VirtualMachines')
    $enabledPlans = @($pricings | Where-Object { $_.name -in $corePlans -and $_.properties -and $_.properties.pricingTier -eq 'Standard' }).Count

    $tw = $alertMetrics.ThisWeek
    $svcChecks = [ordered]@{
        DefenderXdrSync  = $xdrSynced
        DefenderForCloud = ($enabledPlans -eq $corePlans.Count)
        FalsePositiveSla = ($tw.ClosedIncidents -eq 0 -or $tw.FalsePositivePct -le $maxFpr)
        HighMttaSla      = ($tw.HighIncidents -eq 0 -or $tw.HighMedianMttaMinutes -le $maxHighMtta)
        SoarUsage        = ($tw.TotalIncidents -eq 0 -or $tw.AutomationRatePct -ge $minAutoRate)
    }
    $svcPassed = @($svcChecks.Values | Where-Object { $_ }).Count
    $svcScore = [math]::Round(($svcPassed / [double]$svcChecks.Count) * 5.0, 2)

    # Process hybrid score (0-5): combines automated detection-as-code + incident hygiene with attested Process controls.
    $procAutoChecks = [ordered]@{
        DetectionAsCode = ($repos.Count -gt 0)
        IncidentHygiene = ($tw.ClosedIncidents -eq 0 -or $tw.ClassifiedPct -ge $minClassified)
    }
    $procAutoPassed = @($procAutoChecks.Values | Where-Object { $_ }).Count
    $procAutoScore = [math]::Round(($procAutoPassed / [double]$procAutoChecks.Count) * 5.0, 2)

    $busAtt = Get-MtSocCmmAttestation -Domain 'Business'
    $pplAtt = Get-MtSocCmmAttestation -Domain 'People'
    $prcAtt = Get-MtSocCmmAttestation -Domain 'Process'

    $procScore = if ($prcAtt.Found -and $null -ne $prcAtt.Average) {
        [math]::Round(($procAutoScore + $prcAtt.Average) / 2.0, 2)
    } else {
        $procAutoScore
    }
    $procBasis = if ($prcAtt.Found -and $null -ne $prcAtt.Average) {
        "Auto ($procAutoPassed/$($procAutoChecks.Count)) + $($prcAtt.Controls.Count) attested controls"
    } else {
        "Automated only ($procAutoPassed/$($procAutoChecks.Count) technical signals)"
    }

    $domainScores = @(
        [pscustomobject]@{
            Domain = 'Business'
            Mode   = 'Attested'
            Score  = $busAtt.Average
            Basis  = if ($busAtt.Found) { "$($busAtt.Controls.Count) attested control(s)" } else { 'Configure SocCmm.AttestationPath' }
        }
        [pscustomobject]@{
            Domain = 'People'
            Mode   = 'Attested'
            Score  = $pplAtt.Average
            Basis  = if ($pplAtt.Found) { "$($pplAtt.Controls.Count) attested control(s)" } else { 'Configure SocCmm.AttestationPath' }
        }
        [pscustomobject]@{
            Domain = 'Process'
            Mode   = if ($prcAtt.Found) { 'Hybrid' } else { 'Automated' }
            Score  = $procScore
            Basis  = $procBasis
        }
        [pscustomobject]@{
            Domain = 'Technology'
            Mode   = 'Automated'
            Score  = $techScore
            Basis  = "$techPassed/$($techChecks.Count) Sentinel technical controls met"
        }
        [pscustomobject]@{
            Domain = 'Services'
            Mode   = 'Automated'
            Score  = $svcScore
            Basis  = "$svcPassed/$($svcChecks.Count) Defender & SLA controls met"
        }
    )

    $scoredDomains = @($domainScores | Where-Object { $null -ne $_.Score })
    $overall = if ($scoredDomains.Count -gt 0) {
        [math]::Round((($scoredDomains | Measure-Object -Property Score -Average).Average), 2)
    } else {
        0.0
    }

    $maturitySnapshot = [pscustomobject][ordered]@{
        overallScore = $overall
        targetLevel  = $targetLevel
        domains      = [ordered]@{
            Business   = $busAtt.Average
            People     = $pplAtt.Average
            Process    = $procScore
            Technology = $techScore
            Services   = $svcScore
        }
    }

    $history = @(Update-MtSocMetricsHistory -LogMetrics $logMetrics -AlertMetrics $alertMetrics -MaturitySummary $maturitySnapshot)
    Add-MtSocDashboardAttachment -DomainScores $domainScores -LogMetrics $logMetrics -AlertMetrics $alertMetrics -History $history -TargetLevel $targetLevel

    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| SOC-CMM Domain | Mode | Score (0–5) | Target | Evidence Basis |')
    $md.Add('| --- | --- | ---: | ---: | --- |')
    foreach ($d in $domainScores) {
        $scoreText = if ($null -ne $d.Score) { "**$($d.Score)**" } else { '_Not attested_' }
        $md.Add("| $($d.Domain) | $($d.Mode) | $scoreText | $targetLevel.0 | $($d.Basis) |")
    }
    $md.Add('')
    $md.Add("**Overall SOC-CMM score (evaluated domains):** **$overall / 5.0** (Target: **$targetLevel.0**)")

    $belowTarget = @($scoredDomains | Where-Object { $_.Score -lt $targetLevel })
    $passed = ($overall -ge $targetLevel) -and ($belowTarget.Count -eq 0)

    if ($passed) {
        Add-MtTestResultDetail -Result ("Well done. Every evaluated SOC-CMM domain meets or exceeds target maturity Level **$targetLevel.0** (overall: **$overall / 5.0**).`n`n" + ($md -join "`n"))
    } else {
        $gapNames = ($belowTarget | ForEach-Object { "$($_.Domain) ($($_.Score))" }) -join ', '
        Add-MtTestResultDetail -Result ("SOC-CMM maturity is below target Level **$targetLevel.0** (overall: **$overall / 5.0**). Domain(s) below target: $gapNames.`n`n" + ($md -join "`n"))
    }

    return $passed
}
