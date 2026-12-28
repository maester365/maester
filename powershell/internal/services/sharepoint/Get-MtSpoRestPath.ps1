function Get-MtSpoRestPath {
    <#
    .SYNOPSIS
    Names the SharePoint admin REST path that a SharePoint cmdlet reads, or returns $null when Maester does
    not know a REST form for it.

    .DESCRIPTION
    Each path is read with GET {admin host}/{path}, the SharePoint admin REST API that the SharePoint Online
    Management Shell and PnP.PowerShell call. Get-SPOTenant and Get-PnPTenant read the same tenant settings.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $Command
    )

    $paths = @{
        'Get-PnPTenant' = '_api/SPO.Tenant'
        'Get-SPOTenant' = '_api/SPO.Tenant'
    }
    return $paths[$Command]
}
