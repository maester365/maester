function Test-MtCisaSpoVerificationCodeReauth {
    <#
    .SYNOPSIS
    Checks state of verification code reauthentication for SharePoint Online

    .DESCRIPTION
    Reauthentication with verification code SHOULD be required after thirty days or less.

    .EXAMPLE
    Test-MtCisaSpoVerificationCodeReauth

    Returns true if verification code reauthentication is required within 30 days or less

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaSpoVerificationCodeReauth
    #>
    [MaesterTest(
        Id = 'CISA.MS.SHAREPOINT.3.3',
        Title = 'Reauthentication days for people who use a verification code SHALL be set to 30 days or less.',
        Product = 'sharepoint',
        Feature = 'external-sharing',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1213.002', 'T1530'),
        Control = 'cisa-scuba:MS.SHAREPOINT.3.3',
        Service = 'SharePointOnline',
        Author = 'Mynster9361',
        Contributor = ('JeremyFinney-lgtm', 'earbona23')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $spoTenant = Get-MtSpo

    # SCuBA applies this policy when sharing is Anyone, New and existing guests, or Existing guests.
    if ($spoTenant.SharingCapability -notin @(
        "ExternalUserAndGuestSharing",
        "ExternalUserSharingOnly",
        "ExistingExternalUserSharingOnly"
    )) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    # EmailAttestationRequired: $true = verification code required, $false = not required
    # EmailAttestationReAuthDays: number of days before reauthentication is required
    # CISA requires <= 30 days
    $testResult = $spoTenant.EmailAttestationRequired -eq $true -and
        $null -ne $spoTenant.EmailAttestationReAuthDays -and
        $spoTenant.EmailAttestationReAuthDays -le 30

    if ($testResult) {
        $testResultMarkdown = "Well done. Verification code reauthentication is required every $($spoTenant.EmailAttestationReAuthDays) day(s).`n`n**Data source:** SharePoint Online tenant settings."
    } else {
        $testResultMarkdown = "Verification code reauthentication is not properly configured.`n`n**Data source:** SharePoint Online tenant settings.`n`n* Email attestation required: ``$($spoTenant.EmailAttestationRequired)``  `n* Reauthentication days: ``$($spoTenant.EmailAttestationReAuthDays)``"
    }

    Add-MtTestResultDetail -Result $testResultMarkdown -Severity Medium

    return $testResult
}
