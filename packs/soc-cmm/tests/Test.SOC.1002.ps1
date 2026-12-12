function Test-MtSocSentinelRetention {
    <#
    .SYNOPSIS
    Checks that the Microsoft Sentinel Log Analytics workspace retains interactive security logs for at least 90 days.

    .DESCRIPTION
    Microsoft Sentinel includes 90 days of interactive retention at no additional charge. Shorter retention
    windows hinder threat hunting, dwell-time investigations, and forensic timelines.
    #>
    [MaesterTest(
        Id                 = 'SOC.1002',
        Title              = 'Microsoft Sentinel workspace retains interactive security logs for at least 90 days.',
        Product            = 'azure',
        Feature            = 'sentinel',
        Area               = 'data-protection',
        ResourceType       = 'AzureResource',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = 'T1685.002',
        Control            = 'nist-800-53-r5:AU-11',
        Service            = 'Azure',
        Permission         = 'Azure:Role:Log Analytics Reader',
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

    $minDays = [int](Get-MtSetting -Name 'SocCmm.MinRetentionDays' -Default 90)
    $actualDays = $workspace.RetentionInDays

    if ($null -eq $actualDays) {
        Add-MtTestResultDetail -Result "Could not determine the interactive retention period on workspace **$(Get-MtSocSafeMarkdown $workspace.WorkspaceName)**."
        return $false
    }

    $passed = $actualDays -ge $minDays
    $wsName = Get-MtSocSafeMarkdown $workspace.WorkspaceName
    $table = "| Property | Value |`n| --- | --- |`n| Workspace | $wsName |`n| Current interactive retention | **$actualDays days** |`n| Required minimum | **$minDays days** |"

    if ($passed) {
        Add-MtTestResultDetail -Result "Well done. Workspace **$wsName** retains interactive security logs for **$actualDays days** (minimum: $minDays days).`n`n$table"
    } else {
        Add-MtTestResultDetail -Result "Workspace **$wsName** only retains interactive security logs for **$actualDays days**, below the **$minDays-day** minimum.`n`n$table"
    }

    return $passed
}
