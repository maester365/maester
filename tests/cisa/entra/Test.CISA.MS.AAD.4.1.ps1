function Test-MtCisaDiagnosticSettings {
    <#
    .SYNOPSIS
    Checks for configuration of Entra diagnostic settings

    .DESCRIPTION
    Security logs SHALL be sent to the agency's security operations center for monitoring.

    By default the check requires the log categories that the CISA SCuBA baseline names. RequiredLogCategories
    replaces that list, for a benchmark that names other categories.

    .EXAMPLE
    Test-MtCisaDiagnosticSettings

    Returns true if diagnostic settings for the appropriate logs are configured

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaDiagnosticSettings
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Diagnostic Settings is a specific term')]
    [MaesterTest(
        Id = 'CISA.MS.AAD.4.1',
        Title = 'Security logs SHALL be sent to the agency''s security operations center for monitoring.',
        Product = 'entra',
        Feature = 'monitoring',
        Area = 'logging-and-detection',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1685.002',
        Control = 'cisa-scuba:MS.AAD.4.1',
        Service = ('Graph', 'Azure'),
        License = 'AAD_PREMIUM',
        Author = 'soulemike',
        Contributor = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The log categories that a diagnostic setting must send. Empty uses the categories CISA names.
        [string[]] $RequiredLogCategories
    )

    $cisaLogs = @(
        "AuditLogs",
        "SignInLogs",
        "RiskyUsers",
        "UserRiskEvents",
        "NonInteractiveUserSignInLogs",
        "ServicePrincipalSignInLogs",
        "ADFSSignInLogs",
        "RiskyServicePrincipals",
        "ServicePrincipalRiskEvents",
        "EnrichedOffice365AuditLogs",
        "MicrosoftGraphActivityLogs",
        "ManagedIdentitySignInLogs"
    )
    if ($RequiredLogCategories) {
        $cisaLogs = @($RequiredLogCategories)
    }

    $responses = @{}
    foreach ($resource in 'diagnosticSettingsCategories', 'diagnosticSettings') {
        $response = Invoke-AzRestMethod -Method GET -Path "/providers/microsoft.aadiam/${resource}?api-version=2017-04-01-preview" -ErrorAction Stop
        if ($response.StatusCode -in 401, 403) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
            return $null
        }
        if ($response.StatusCode -ne 200) {
            throw "Could not read $resource (HTTP $($response.StatusCode))."
        }

        $body = ConvertFrom-Json -InputObject $response.Content -NoEnumerate -ErrorAction Stop
        if ($body -is [array] -or $body.value -isnot [array] -or $body.nextLink) {
            throw "Incomplete or invalid response for $resource."
        }
        $responses[$resource] = $body.value
    }

    $logs = foreach ($category in $responses.diagnosticSettingsCategories) {
        if ($category.name -isnot [string] -or [string]::IsNullOrWhiteSpace($category.name) -or
            $category.properties.categoryType -isnot [string] -or [string]::IsNullOrWhiteSpace($category.properties.categoryType)) {
            throw 'Invalid diagnostic log category.'
        }
        if ($category.properties.categoryType -eq 'Logs') { $category.name }
    }
    if (-not $logs) {
        $prefix = 'No diagnostic log categories were returned. Required log categories unavailable:'
        $names = $cisaLogs -join ', '
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "$prefix $names." -Result "Skipped. $prefix $(Get-MtSafeMarkdown $names)."
        return $null
    }

    # A collection of two false values is truthy. Collect only categories explicitly enabled in at least one setting.
    $enabledLogs = foreach ($setting in $responses.diagnosticSettings) {
        if ($setting.properties.logs -isnot [array]) {
            throw 'Could not read the logs of a diagnostic setting.'
        }
        foreach ($log in $setting.properties.logs) {
            if ($log.category -isnot [string] -or [string]::IsNullOrWhiteSpace($log.category) -or $log.enabled -isnot [bool]) {
                throw 'Invalid log category or enabled flag in a diagnostic setting.'
            }
            if ($log.enabled) { $log.category }
        }
    }

    $unavailable = @($cisaLogs | Where-Object { $_ -notin $logs })
    $disabled = @($cisaLogs | Where-Object { $_ -in $logs -and $_ -notin $enabledLogs })
    $link = "https://entra.microsoft.com/#view/Microsoft_AAD_IAM/DiagnosticSettingsMenuBlade/~/General"

    if ($disabled.Count -eq 0) {
        if ($unavailable.Count -gt 0) {
            $prefix = 'Required log categories unavailable:'
            $names = $unavailable -join ', '
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "$prefix $names." -Result "Skipped. $prefix $(Get-MtSafeMarkdown $names)."
            return $null
        }
        Add-MtTestResultDetail -Result "Well done. Your tenant's [diagnostic settings]($link) enable all required log categories."
        return $true
    }

    $result = if ($responses.diagnosticSettings.Count -eq 0) {
        "No diagnostic settings are configured. [Configure diagnostic settings]($link)."
    } else {
        "Your tenant's [diagnostic settings]($link) do not enable all required log categories."
    }
    $result += "`n`n| Log Name | Result |`n| --- | --- |`n"
    foreach ($log in (@($logs) + $unavailable | Sort-Object -Unique)) {
        $status = if ($log -in $unavailable) { '❔ Unavailable' }
        elseif ($log -in $enabledLogs) { '✅ Pass' }
        elseif ($log -in $cisaLogs) { '❌ Fail' }
        else { '❔ Optional' }
        $result += "| $(Get-MtSafeMarkdown $log) | $status |`n"
    }
    Add-MtTestResultDetail -Result $result
    return $false
}
