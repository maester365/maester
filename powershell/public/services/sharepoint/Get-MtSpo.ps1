function Get-MtSpo {
    <#
    .SYNOPSIS
    Retrieves SharePoint Online tenant settings, over REST or via PnP, with session caching.

    .DESCRIPTION
    Returns the full SPO tenant configuration. When Maester keeps a SharePoint Online token (Connect-Maester
    -UseRest or Set-MtServiceToken -Service SharePointOnline), it reads the SharePoint admin REST API
    (_api/SPO.Tenant) and returns the settings shaped like Get-PnPTenant's output; otherwise it calls
    Get-PnPTenant.
    Results are cached in $__MtSession.SpoCache for the duration of the session.
    Use -ClearCache to call Get-PnPTenant again. Over REST, -ClearCache reshapes the settings but does not read
    them again: a run reports on one snapshot, so the REST read stays in the session's service cache.

    .EXAMPLE
    Get-MtSpo

    Returns the cached (or freshly retrieved) SPO tenant settings.

    .EXAMPLE
    Get-MtSpo -ClearCache

    Clears the cached settings and, without a SharePoint Online token, retrieves fresh data from Get-PnPTenant.

    .LINK
    https://maester.dev/docs/commands/Get-MtSpo
    #>
    [CmdletBinding()]
    param(
        # Clear the cached SPO tenant settings (fresh data from Get-PnPTenant; over REST, the session's read).
        [switch]$ClearCache
    )

    if ($ClearCache) {
        $__MtSession.SpoCache = @{}
        Write-Verbose "SPO cache cleared."
    }

    if ($null -eq $__MtSession.SpoCache['SpoTenant']) {
        Write-Verbose "SPO tenant settings not in cache, requesting."
        $response = if (Test-MtServiceRestUsable -Service SharePointOnline -ModuleCommand 'Get-PnPTenant') {
            ConvertFrom-MtSpoTenant -Tenant (Invoke-MtServiceCommand -Service SharePointOnline -Command Get-SPOTenant | Select-Object -First 1)
        } else {
            Get-PnPTenant -ErrorAction Stop
        }
        $__MtSession.SpoCache['SpoTenant'] = $response
    } else {
        Write-Verbose "SPO tenant settings in cache."
        $response = $__MtSession.SpoCache['SpoTenant']
    }

    return $response
}
