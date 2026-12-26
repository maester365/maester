function Test-MtIntuneDiagnosticSettings {
    <#
    .SYNOPSIS
    Check the Intune Diagnostic Settings for Audit Logs.
    .DESCRIPTION
    Enumerate all diagnostic settings for Intune and check if Audit Logs are being sent to a destination (Log Analytics, Storage Account, Event Hub).

    .EXAMPLE
    Test-MtIntuneDiagnosticSettings

    Returns true if any Intune diagnostic settings include Audit Logs and are being sent to a destination (Log Analytics, Storage Account, Event Hub).

    .LINK
    https://maester.dev/docs/commands/Test-MtIntuneDiagnosticSettings
    #>
    [MaesterTest(
        Id = 'MT.1100',
        Title = 'Intune Diagnostic Settings should include Audit Logs',
        Product = 'intune',
        Feature = 'tenant-administration',
        Area = 'logging-and-detection',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1685.002',
        Control = 'nist-800-53-r5:AU-12',
        Service = 'Azure',
        License = 'INTUNE_A',
        Author = 'nicolonsky',
        Contributor = 'SamErde'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Multiple diagnostic settings can exist.')]
    param()

    Write-Verbose 'Retrieving Intune Diagnostic Settings status...'
    $diagnosticSettingsResponse = Invoke-MtAzureRequest -RelativeUri '/providers/microsoft.intune/diagnosticSettings' -ApiVersion '2017-04-01-preview'
    if ($null -eq $diagnosticSettingsResponse -or ($diagnosticSettingsResponse.PSObject.Properties['nextLink'] -and -not [string]::IsNullOrWhiteSpace([string]$diagnosticSettingsResponse.nextLink))) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Insufficient permissions to read Intune diagnostic settings in Azure.'
        return $null
    }

    $diagnosticSettings = @($diagnosticSettingsResponse.value | Where-Object { $null -ne $_ })
    $testResultMarkdown = ''
    if ($diagnosticSettings) {
        $testResultMarkdown += "Intune Diagnostic Settings:`n"
        $testResultMarkdown += "| Name | IncludesAuditLogs | Destination |`n"
        $testResultMarkdown += "| --- | --- | --- |`n"
        foreach ($entry in $diagnosticSettings) {
            # check if AuditLogs category is enabled for this diagnostic setting
            $auditLogs = $entry.properties.logs | Where-Object { $_.category -eq 'AuditLogs' -and $_.enabled -eq $true }
            # determine the target destination for the diagnostic setting
            $target = if ($entry.properties.storageAccountId) {
                'Storage Account'
            } elseif ($entry.properties.workspaceId) {
                'Log Analytics'
            } elseif ($entry.properties.eventHubAuthorizationRuleId) {
                'Event Hub'
            } else {
                'Unknown'
            }
            if ($auditLogs) {
                Write-Verbose ('Diagnostic settings for AuditLogs found: {0}' -f $entry.name)
            } else {
                Write-Verbose ('Diagnostic settings: {0} do not include AuditLogs' -f $entry.name)
            }
            $testResultMarkdown += "| $($entry.name) | {0} | $target |`n" -f (($entry.properties.logs | Where-Object { $_.enabled } | Select-Object -ExpandProperty category) -join ",")
        }
    } else {
        $testResultMarkdown += "No Intune Diagnostic Settings found."
    }
    Add-MtTestResultDetail -Result $testResultMarkdown
    return [bool]($diagnosticSettings | Where-Object { $_.properties.logs | Where-Object { $_.category -eq 'AuditLogs' -and $_.enabled -eq $true } })
}
