function Test-MtCisTeamsEmailToChannelDisabled {
    <#
    .SYNOPSIS
        Ensure email into Teams channels is restricted

    .DESCRIPTION
        Checks that the Global Teams client configuration does not allow email to a channel email address, or allows
        it only from the SMTP domains in RestrictedSenderList (CIS v8 accepts both).
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (8.1.2, L1)

    .EXAMPLE
        Test-MtCisTeamsEmailToChannelDisabled

        Returns true if channel email is off, or limited to at least one approved sender domain.

    .LINK
        https://maester.dev/docs/commands/Test-MtCisTeamsEmailToChannelDisabled
    #>
    [MaesterTest(
        Id = 'CIS.M365.8.1.2',
        Title = 'Ensure email into Teams channels is restricted',
        Product = 'teams',
        Feature = 'messaging',
        Area = 'external-access',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = 'T1566',
        Control = ('cis-m365:8.1.2', 'nist-800-53-r5:AC-20'),
        Service = 'Teams',
        Author = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Fail when channel email is on, even when it is limited to approved SMTP domains, as CISA MS.TEAMS.4.1 asks.
        # By default CIS v8 accepts channel email that is limited to at least one domain.
        [switch] $RequireDisabled
    )

    Write-Verbose 'Test-MtCisTeamsEmailToChannelDisabled: Checking the Global Teams client configuration'
    $clientConfig = Invoke-MtTeamsCommand -Command Get-CsTeamsClientConfiguration -Identity Global
    $setting = $clientConfig.AllowEmailIntoChannel
    # RestrictedSenderList holds the accepted SMTP domains as one string separated by semicolons.
    $domains = @(([string]$clientConfig.RestrictedSenderList) -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $testResult = $setting -eq $false -or (-not $RequireDisabled -and $setting -eq $true -and $domains.Count -gt 0)

    $displayValue = if ($null -eq $setting) { 'Not found' } else { $setting }
    $domainValue = if ($domains.Count -gt 0) { Get-MtSafeMarkdown -Text ($domains -join ', ') } else { 'None' }
    $resultMarkdown = if ($setting -eq $false) {
        "Well done. Users cannot send emails to a channel email address.`n`n"
    } elseif ($testResult) {
        "Well done. Channel email is accepted only from the approved SMTP domains.`n`n"
    } elseif ($RequireDisabled -and $domains.Count -gt 0) {
        "Users can send emails to a channel email address. Limiting it to approved SMTP domains is not enough: email integration must be turned off.`n`n"
    } else {
        "Users can send emails to a channel email address from any domain.`n`n"
    }
    $resultMarkdown += "| Setting | Value | Result |`n"
    $resultMarkdown += "| --- | --- | --- |`n"
    $resultMarkdown += "| AllowEmailIntoChannel | $displayValue | $(if ($setting -eq $false) { 'Pass' } elseif ($testResult) { 'Pass (limited to the domains below)' } else { 'Fail' }) |`n"
    $resultMarkdown += "| RestrictedSenderList | $domainValue | $(if ($setting -eq $false) { 'Not needed' } elseif ($RequireDisabled) { 'Not accepted' } elseif ($domains.Count -gt 0) { 'Pass' } else { 'Fail' }) |"

    Add-MtTestResultDetail -Result $resultMarkdown
    return $testResult
}
