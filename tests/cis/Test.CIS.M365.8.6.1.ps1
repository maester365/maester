function Test-MtCisTeamsReportSecurityConcerns {
    <#
    .SYNOPSIS
    Ensure users can report security concerns in Teams

    .DESCRIPTION
    Ensures users can report security concerns in Teams, and that reported Teams items go only to the organisation's
    reporting mailbox (CIS v8: ReportChatMessageEnabled False, ReportChatMessageToCustomizedAddressEnabled True and a
    reporting mailbox in ReportChatMessageAddresses). The Outlook reporting addresses are shown for information only.
    CIS Microsoft 365 Foundations Benchmark v8.0.0 (8.6.1, E5 L1)

    .EXAMPLE
    Test-MtCisTeamsReportSecurityConcerns

    Returns true if users can report security concerns in Teams and reports go only to the reporting mailbox

    .LINK
    https://maester.dev/docs/commands/Test-MtCisTeamsReportSecurityConcerns
    #>
    [MaesterTest(
        Id = 'CIS.M365.8.6.1',
        Title = 'Ensure users can report security concerns in Teams',
        Product = 'teams',
        RelatedProduct = 'defender',
        Feature = 'messaging',
        Area = 'email-protection',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1566',
        Control = ('cis-m365:8.6.1', 'nist-800-53-r5:IR-6'),
        Service = ('Teams', 'ExchangeOnline'),
        License = ('ATP_ENTERPRISE', 'DEFENDER_XDR'),
        Author = 'HenrikPiecha',
        Contributor = 'merill'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Allow')]
    param()

    Write-Verbose 'Test-MtCisTeamsReportSecurityConcerns: Checking if users can report security concerns in Teams to internal destination'

    $messagingPolicy = Invoke-MtTeamsCommand -Command Get-CsTeamsMessagingPolicy -Identity Global
    $reportPolicy = @(Get-MtExo -Request ReportSubmissionPolicy) | Select-Object -First 1

    $chatAddresses = @($reportPolicy.ReportChatMessageAddresses | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    $checks = [ordered]@{
        'AllowSecurityEndUserReporting'               = @{ Value = $messagingPolicy.AllowSecurityEndUserReporting; Pass = $messagingPolicy.AllowSecurityEndUserReporting -eq $true }
        'ReportChatMessageEnabled'                    = @{ Value = $reportPolicy.ReportChatMessageEnabled; Pass = $reportPolicy.ReportChatMessageEnabled -eq $false }
        'ReportChatMessageToCustomizedAddressEnabled' = @{ Value = $reportPolicy.ReportChatMessageToCustomizedAddressEnabled; Pass = $reportPolicy.ReportChatMessageToCustomizedAddressEnabled -eq $true }
        'ReportChatMessageAddresses'                  = @{ Value = $chatAddresses -join ', '; Pass = $chatAddresses.Count -gt 0 }
    }
    $return = $null -ne $messagingPolicy -and $null -ne $reportPolicy -and @($checks.Values | Where-Object { -not $_.Pass }).Count -eq 0

    $result = "| Setting | Value | Status |`n"
    $result += "| --- | --- | --- |`n"
    foreach ($check in $checks.GetEnumerator()) {
        $value = if ($null -eq $check.Value.Value -or "$($check.Value.Value)" -eq '') { 'Not set' } else { Get-MtSafeMarkdown -Text "$($check.Value.Value)" }
        $result += "| $($check.Key) | $value | $(if ($check.Value.Pass) { '✅ Pass' } else { '❌ Fail' }) |`n"
    }
    # CIS v8 no longer audits the Outlook reporting addresses here; they are shown for information.
    foreach ($name in 'ReportJunkAddresses', 'ReportNotJunkAddresses', 'ReportPhishAddresses') {
        $value = @($reportPolicy.$name | Where-Object { $_ }) -join ', '
        $result += "| $name | $(if ($value) { Get-MtSafeMarkdown -Text $value } else { 'Not set' }) | Information |`n"
    }

    if ($return) {
        $testResultMarkdown = "Well done. Users can report security concerns in Teams, and reported items go only to the reporting mailbox.`n`n%TestResult%"
    } elseif ($null -eq $reportPolicy) {
        $testResultMarkdown = "No report submission policy was returned, so the reporting destination could not be confirmed. Configure the Teams user reported settings in the Microsoft Defender portal.`n`n%TestResult%"
    } else {
        $testResultMarkdown = "Users cannot report security concerns in Teams, or reported Teams items are not sent only to a reporting mailbox.`n`n%TestResult%"
    }

    $testResultMarkdown = $testResultMarkdown.Replace('%TestResult%', $result)
    Add-MtTestResultDetail -Result $testResultMarkdown
    return $return
}
