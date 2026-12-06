function Get-MtDiscoveredFramework {
    <#
    .SYNOPSIS
    Returns the frameworks of custom and pack suites that discovery found in this session.

    .DESCRIPTION
    The frameworks kept by Register-MtDiscoveredFramework, each with Key, Name, Version, Url, File, Requirements and
    IsValid, as Get-MtSuiteFramework reads them. Returns nothing before the first discovery.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if ($script:__MtDiscoveredFramework) { $script:__MtDiscoveredFramework.Values }
}
