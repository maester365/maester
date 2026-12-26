function Test-MtTeamsAllowAllKnownDomain {
    <#
    .SYNOPSIS
    Says whether a Teams federation configuration's AllowedDomains value means "allow all known domains".

    .DESCRIPTION
    The MicrosoftTeams module returns AllowedDomains as a deserialized object whose type name (and string
    value) contains AllowAllKnownDomains when every domain is allowed, and an object with an AllowedDomain
    list when only some are. The Teams configuration API that Maester reads over REST sends an empty object
    ({}) for the first and an object with an AllowedDomain list for the second. This reads both.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $AllowedDomains
    )

    if ($null -eq $AllowedDomains) { return $false }
    if ("$($AllowedDomains.PSObject.TypeNames -join ' ') $AllowedDomains" -match 'AllowAllKnownDomains') { return $true }
    if ($AllowedDomains -is [System.Collections.IDictionary]) { return -not $AllowedDomains.Contains('AllowedDomain') }
    if ($AllowedDomains -is [pscustomobject]) { return $null -eq $AllowedDomains.PSObject.Properties['AllowedDomain'] }
    return $false
}
