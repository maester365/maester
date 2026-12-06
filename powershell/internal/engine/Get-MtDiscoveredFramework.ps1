function Get-MtDiscoveredFramework {
    <#
    .SYNOPSIS
    Returns the frameworks of custom and pack suites that discovery read in the current run.

    .DESCRIPTION
    The frameworks kept by Register-MtDiscoveredFramework, each with Key, Name, Version, Url, File, Requirements and
    IsValid, as Get-MtSuiteFramework reads them. Returns nothing before the first discovery of the run.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if ($__MtSession.DiscoveredFramework) { $__MtSession.DiscoveredFramework.Values }
}
