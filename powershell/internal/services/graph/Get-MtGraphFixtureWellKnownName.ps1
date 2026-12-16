function Get-MtGraphFixtureWellKnownName {
    <#
    .SYNOPSIS
    Internal: Returns the display names that Graph fixture sanitisation keeps, because checks select objects by them.

    .DESCRIPTION
    Sanitisation replaces the display name of every object that belongs to the tenant. Some of those objects are
    created in the tenant by a Microsoft service, which gives them a name of its own, and a check can only find
    them by that name: the Global Secure Access traffic forwarding profiles are enterprise applications named
    GSA-...trafficforwardingprofile, a Microsoft-managed Conditional Access policy starts with "Microsoft-managed:".
    Replacing those names would make a replayed test take another branch than it did against the tenant, and the
    names say nothing about the tenant.

    This is the list of those names, as one pattern. When a new check selects objects by a name that a Microsoft
    service gives them, add the name here, in the same commit.

    For a name that only one recording needs, use Enable-MtGraphFixture -PreserveValue.

    .EXAMPLE
    (Get-MtGraphFixtureWellKnownName).IsMatch('GSA-Internettrafficforwardingprofile')

    Returns true: the name is kept.
    #>
    [CmdletBinding()]
    [OutputType([regex])]
    param()

    if ($script:__MtGraphFixtureWellKnownNames) { return $script:__MtGraphFixtureWellKnownNames }

    $names = @(
        # Global Secure Access traffic forwarding profiles (MT.1189): GSA-Microsoft365trafficforwardingprofile,
        # GSA-Internettrafficforwardingprofile and GSA-Privateaccesstrafficforwardingprofile.
        '^GSA-[A-Za-z0-9]+trafficforwardingprofile$'
        # Conditional Access policies that Microsoft creates and names (MT.1224).
        '^Microsoft-managed:'
        # The account Microsoft Entra Connect creates (CIS.M365.5.2.3.4).
        '^On-Premises Directory Synchronization Service Account$'
    )
    $options = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
    $script:__MtGraphFixtureWellKnownNames = [regex]::new('(?:' + ($names -join '|') + ')', $options)
    return $script:__MtGraphFixtureWellKnownNames
}
