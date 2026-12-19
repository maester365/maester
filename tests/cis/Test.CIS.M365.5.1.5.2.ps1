function Test-MtCisAdminConsentWorkflowEnabled {
    <#
    .SYNOPSIS
        Checks if the admin consent workflow is enabled

    .DESCRIPTION
        The admin consent workflow should be enabled, notify reviewers by email and have at least one reviewer (user,
        group or role), so that requests reach someone who can act on them.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.5.2, L1)

    .EXAMPLE
        Test-MtCisAdminConsentWorkflowEnabled

        Returns true if admin consent workflow is enabled

    .LINK
        https://maester.dev/docs/commands/Test-MtCisAdminConsentWorkflowEnabled
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.5.2',
        Title = 'Ensure the admin consent workflow is enabled',
        Product = 'entra',
        Feature = 'app-consent',
        Area = 'applications',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1528',
        Control = ('cis-m365:5.1.5.2', 'nist-800-53-r5:CM-4', 'secure-score:aad_admin_consent_workflow'),
        Service = 'Graph',
        Author = 'oed-metzb',
        Contributor = 'Mynster9361'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting settings...'
    $settings = Invoke-MtGraphRequest -RelativeUri "policies/adminConsentRequestPolicy"

    Write-Verbose 'Executing checks'
    # CIS v8: the workflow is on, reviewers get email notifications, and at least one reviewer is set.
    $policy = @($settings)[0]
    $reviewers = @($policy.reviewers | Where-Object { $_ })
    $checks = [ordered]@{
        'Users can request admin consent to apps they are unable to consent to' = $policy.isEnabled -eq $true
        'Selected users will receive email notifications for requests' = $policy.notifyReviewers -eq $true
        'At least one reviewer is selected' = $reviewers.Count -gt 0
    }
    $testResult = @($checks.Values | Where-Object { -not $_ }).Count -eq 0

    if ($testResult) {
        $testResultMarkdown = "Well done. The admin consent workflow is enabled, has reviewers and notifies them.`n`n%TestResult%"
    } else {
        $testResultMarkdown = "The admin consent workflow is not enabled, has no reviewer or does not notify reviewers.`n`n%TestResult%"
    }

    $resultMd = "| Setting | Result |`n"
    $resultMd += "| --- | --- |`n"
    foreach ($check in $checks.GetEnumerator()) {
        $resultMd += "| $($check.Key) | $(if ($check.Value) { '✅ Pass' } else { '❌ Fail' }) |`n"
    }
    if ($reviewers.Count -gt 0) {
        $resultMd += "`nReviewers: $(($reviewers | ForEach-Object { $_.query }) -join ', ')`n"
    }

    $testResultMarkdown = $testResultMarkdown -replace '%TestResult%', $resultMd

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
