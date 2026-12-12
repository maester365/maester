function Test-MtSocSentinelTiAndUeba {
    <#
    .SYNOPSIS
    Checks that Microsoft Sentinel Threat Intelligence connectors and User and Entity Behavior Analytics (UEBA) are enabled.

    .DESCRIPTION
    Checks Sentinel settings for an active Ueba configuration and queries Sentinel dataConnectors for active
    Threat Intelligence feeds (such as ThreatIntelligence, ThreatIntelligenceTaxii, or MicrosoftDefenderThreatIntelligence).
    #>
    [MaesterTest(
        Id                 = 'SOC.1005',
        Title              = 'Microsoft Sentinel has Threat Intelligence feeds and UEBA enabled.',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'logging-and-detection',
        ResourceType       = 'Connector',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'T1078.004',
        Control            = 'nist-800-53-r5:SI-4',
        Service            = 'Azure',
        Permission         = 'Azure:Role:Microsoft Sentinel Reader',
        Tag                = ('SOC-CMM', 'SOC-CMM-Technology', 'Sentinel'),
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $workspace = Get-MtSocWorkspace
    if (-not $workspace) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    $settings = Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'settings'
    $connectors = Invoke-MtSocSentinelRequest -Workspace $workspace -RelativePath 'dataConnectors'

    if ($null -eq $settings -and $null -eq $connectors) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $uebaSetting = @($settings | Where-Object { $_.kind -eq 'Ueba' }) | Select-Object -First 1
    $uebaSources = @($(if ($uebaSetting -and $uebaSetting.properties -and $uebaSetting.properties.dataSources) { $uebaSetting.properties.dataSources }))
    $uebaEnabled = $uebaSources.Count -gt 0

    $tiConnectors = @($connectors | Where-Object {
            $_.kind -match 'ThreatIntelligence' -and
            $_.properties -and $_.properties.dataTypes -and
            (@($_.properties.dataTypes.PSObject.Properties.Value | Where-Object { $_.state -eq 'Enabled' }).Count -gt 0)
        })
    $tiEnabled = $tiConnectors.Count -gt 0

    $passed = $uebaEnabled -and $tiEnabled

    $md = "| Capability | Status | Details |`n| --- | --- | --- |`n"
    $md += "| Entity Behavior Analytics (UEBA) | $(if ($uebaEnabled) { '✅ Enabled' } else { '❌ Disabled' }) | $(if ($uebaEnabled) { $uebaSources -join ', ' } else { 'No UEBA data sources configured' }) |`n"
    $md += "| Threat Intelligence connectors | $(if ($tiEnabled) { '✅ Enabled' } else { '❌ Missing' }) | $(if ($tiEnabled) { ($tiConnectors.kind | Sort-Object -Unique) -join ', ' } else { 'No enabled TI connectors found' }) |"

    if ($passed) {
        Add-MtTestResultDetail -Result "Well done. Both Microsoft Sentinel UEBA and Threat Intelligence ingestion are enabled.`n`n$md"
    } else {
        Add-MtTestResultDetail -Result "Microsoft Sentinel is missing UEBA or Threat Intelligence enrichment capabilities.`n`n$md"
    }

    return $passed
}
