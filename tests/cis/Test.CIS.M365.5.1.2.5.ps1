function Test-MtCisKeepMeSignedInHidden {
    <#
    .SYNOPSIS
        Checks that the option to remain signed in is hidden.

    .DESCRIPTION
        Reads isKeepMeSignedInDisabled from the default company branding and passes when it is true. A tenant without
        a default branding object (404) never changed the setting and gets the default, which shows the option and
        fails. The property is not documented on the organizationalBranding resource, as the CIS audit notes.
        CIS Microsoft 365 Foundations Benchmark v8.0.0 (5.1.2.5, L2)

    .EXAMPLE
        Test-MtCisKeepMeSignedInHidden

        Returns true if users are not offered to stay signed in.

    .LINK
        https://maester.dev/docs/tests/CIS.M365.5.1.2.5
    #>
    [MaesterTest(
        Id = 'CIS.M365.5.1.2.5',
        Title = 'Ensure the option to remain signed in is hidden',
        Product = 'entra',
        Feature = 'user-settings',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = 'T1539',
        Control = ('cis-m365:5.1.2.5', 'nist-800-53-r5:AC-12'),
        Service = 'Graph',
        Permission = 'Graph:Scope:OrganizationalBranding.Read.All|Graph:Scope:Organization.Read.All',
        Author = 'royklo'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose 'Getting the default company branding...'
    $organization = @(Invoke-MtGraphRequest -RelativeUri 'organization')[0]
    $branding = $null
    try {
        $branding = Invoke-MtGraphRequest -RelativeUri "organization/$($organization.id)/branding" -ApiVersion beta
    } catch {
        # A tenant without a default branding object answers 404; the default (show the option) applies.
        if (-not (Test-MtGraphNotFoundError -ErrorRecord $_)) { throw }
    }

    # isKeepMeSignedInDisabled is not documented on the branding resource. If Graph stops returning it, the state is unknown.
    if ($null -ne $branding -and -not $branding.PSObject.Properties['isKeepMeSignedInDisabled']) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Microsoft Graph did not return isKeepMeSignedInDisabled on the company branding, so the setting could not be checked.'
        return $null
    }

    $testResult = $branding.isKeepMeSignedInDisabled -eq $true
    $link = 'https://entra.microsoft.com/#view/Microsoft_AAD_UsersAndTenants/UserManagementMenuBlade/~/UserSettings'
    $value = if ($null -eq $branding) { 'Not set (default: Yes)' } elseif ($testResult) { 'No' } else { 'Yes' }

    $testResultMarkdown = if ($testResult) {
        "Well done. Users are not offered to stay signed in.`n`n"
    } else {
        "Users are offered to stay signed in, which keeps a session for up to 90 days without a new sign-in. Set **Show keep user signed in** to **No** in [User settings]($link).`n`n"
    }
    $testResultMarkdown += "| Setting | Value | Result |`n| --- | --- | --- |`n"
    $testResultMarkdown += "| Show keep user signed in | $value | $(if ($testResult) { '✅ Pass' } else { '❌ Fail' }) |`n"

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
