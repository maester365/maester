function Test-MtCisCommunicateInitiateExternalTeamsUsers {
    <#
    .SYNOPSIS
    Ensure external Teams users cannot initiate conversations

    .DESCRIPTION
    External Teams users cannot initiate conversations
    CIS Microsoft 365 Foundations Benchmark v8.0.0 (8.2.3, L1)

    .EXAMPLE
    Test-MtCisCommunicateInitiateExternalTeamsUsers

    Returns true if external Teams users cannot initiate conversations

    .LINK
    https://maester.dev/docs/commands/Test-MtCisCommunicateInitiateExternalTeamsUsers
    #>
    [MaesterTest(
        Id = 'CIS.M365.8.2.3',
        Title = 'Ensure external Teams users cannot initiate conversations',
        Product = 'teams',
        Feature = 'external-access',
        Area = 'external-access',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1566', 'T1204.001', 'T1204.002'),
        Control = ('cis-m365:8.2.3', 'nist-800-53-r5:AC-20'),
        Service = 'Teams',
        Author = 'Mynster9361',
        Contributor = ('merill', 'julien-ly')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'This test checks multiple users.')]
    param()

    Write-Verbose 'Test-MtCisCommunicateInitiateExternalTeamsUsers: Checking if external unmanaged Teams users cannot initiate conversations'

    $federation = Invoke-MtTeamsCommand -Command Get-CsTenantFederationConfiguration
    $orgSetting = $federation.AllowTeamsConsumerInbound
    $policySetting = $null
    if ($orgSetting -ne $false) {
        $externalAccessPolicy = Invoke-MtTeamsCommand -Command Get-CsExternalAccessPolicy -Identity Global
        $policySetting = $externalAccessPolicy.EnableTeamsConsumerInbound
    }
    $testResult = $orgSetting -eq $false -or $policySetting -eq $false
    $passResult = '✅ Pass'
    $failResult = '❌ Fail'

    $resultMarkdown = if ($testResult) {
        "Well done. The audited Global external access policy or organization setting prevents external unmanaged Teams users from initiating conversations. Custom external access policies assigned to users are not checked.`n`n"
    } else {
        "External unmanaged Teams users can initiate conversations. Turn this off in the Global external access policy or in the organization settings.`n`n"
    }
    $resultMarkdown += "| Setting | Value | Result |`n"
    $resultMarkdown += "| --- | --- | --- |`n"
    $resultMarkdown += "| AllowTeamsConsumerInbound (organization settings) | $(if ($null -eq $orgSetting) { 'Not found' } else { $orgSetting }) | $(if ($orgSetting -eq $false) { $passResult } else { $failResult }) |`n"
    $policyValue = if ($orgSetting -eq $false) { 'Not checked' } elseif ($null -eq $policySetting) { 'Not found' } else { $policySetting }
    $policyResult = if ($orgSetting -eq $false) { 'Not checked' } elseif ($policySetting -eq $false) { $passResult } else { $failResult }
    $resultMarkdown += "| EnableTeamsConsumerInbound (Global external access policy) | $policyValue | $policyResult |`n"
    $resultMarkdown += "`nEither setting turned off meets the CIS recommendation."

    Add-MtTestResultDetail -Result $resultMarkdown
    return $testResult
}
