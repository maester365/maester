function Test-MtAdPasswordComplexityRequired {
    <#
    .SYNOPSIS
    Checks that password complexity is enabled in the default domain password policy.

    .DESCRIPTION
    Reads the "Password must meet complexity requirements" setting of the default domain password policy
    (bit 1 of pwdProperties on the domain object).

    NIST SP 800-63B-4 and the Australian ISM (ISM-2080) advise against composition rules such as this one, and
    recommend long passwords checked against a list of banned passwords instead. So by default the test passes
    when complexity is enabled and asks for a review (Investigate) when it is disabled, rather than failing.
    Organisations whose policy or a control mapping still requires complexity can set RequireComplexity to fail
    the test when it is disabled.

    .PARAMETER RequireComplexity
    Fail the test when complexity is disabled, instead of asking for a review.

    .EXAMPLE
    Test-MtAdPasswordComplexityRequired

    Returns $true if password complexity is enabled. When it is disabled, the result is Investigate.

    .EXAMPLE
    Test-MtAdPasswordComplexityRequired -RequireComplexity

    Returns $false if password complexity is disabled.

    .LINK
    https://maester.dev/docs/commands/Test-MtAdPasswordComplexityRequired
    #>
    [MaesterTest(
        Id = 'AD-PWDPOL-04',
        Title = 'Password complexity should be enabled',
        Product = 'ad',
        Feature = 'password-policy',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Low',
        Mitre = 'T1110',
        Service = 'ActiveDirectory',
        Permission = ('ActiveDirectory:Ldap:domainDNS.pwdProperties:ReadProperty'),
        Author = 'soulemike'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Fail the test when complexity is disabled, instead of asking for a review.
        [switch] $RequireComplexity
    )

    Write-Verbose "Starting Test-MtAdPasswordComplexityRequired"

    # Get AD domain state data (uses cached data if available)
    $adState = Get-MtADDomainState -Categories @('Domain')

    # If unable to retrieve AD data, skip the test
    if ($null -eq $adState) {
        Add-MtTestResultDetail -SkippedBecause NotConnectedActiveDirectory
        return $null
    }

    # Get the default domain password policy
    $passwordPolicy = $adState.Domain
    if ($null -eq $passwordPolicy -or $null -eq $passwordPolicy.PwdProperties) {
        Add-MtTestResultDetail -SkippedBecause NotConnectedActiveDirectory
        return $null
    }
    $complexityEnabled = ($passwordPolicy.PwdProperties -band 1) -ne 0

    $complexityStatus = if ($complexityEnabled) { 'Enabled' } else { 'Disabled' }

    $result = "| Metric | Value |`n"
    $result += "| --- | --- |`n"
    $result += "| Password Complexity | $complexityStatus |`n"
    $result += "| Fails when disabled (RequireComplexity) | $(if ($RequireComplexity) { 'Yes' } else { 'No' }) |`n"

    if ($complexityEnabled) {
        $recommendation = '✅ Password complexity is enabled. Current guidance (NIST SP 800-63B-4, ISM-2080) favours long passwords checked against a banned-password list over composition rules, so also check the minimum length (AD-PWDPOL-03) and your fine-grained password policies (AD-FGPP-*).'
    } elseif ($RequireComplexity) {
        $recommendation = '❌ Password complexity is disabled, and this test is set to require it (RequireComplexity). Enable **Password must meet complexity requirements** in the Default Domain Policy.'
    } else {
        $recommendation = '🔍 Password complexity is disabled. This follows current guidance (NIST SP 800-63B-4, ISM-2080) only if passwords are long and checked against a banned-password list. Confirm the minimum length (AD-PWDPOL-03), your fine-grained password policies (AD-FGPP-*) and how weak passwords are blocked, or enable complexity if a policy or control mapping still requires it.'
    }

    $testResultMarkdown = "$recommendation`n`n$result"

    if (-not $complexityEnabled -and -not $RequireComplexity) {
        Add-MtTestResultDetail -Result $testResultMarkdown -Investigate
        return $null
    }

    Add-MtTestResultDetail -Result $testResultMarkdown

    return $complexityEnabled
}
