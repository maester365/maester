function Assert-MtPowerPlatformTenant {
    <#
    .SYNOPSIS
    Ensures the Power Platform connection belongs to the current Microsoft Graph tenant.

    .DESCRIPTION
    Throws when both connections identify a tenant and those tenant IDs differ. A Power Platform-only run remains
    supported when no Microsoft Graph context is available.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    $graphTenantId = try { [string](Get-MgContext).TenantId } catch { $null }
    $azureTenantId = [string]$__MtSession.PowerPlatformConnection.TenantId
    if ($graphTenantId -and $azureTenantId -and $graphTenantId -ne $azureTenantId) {
        throw "The Azure context tenant ($azureTenantId) does not match the Microsoft Graph tenant ($graphTenantId). Reconnect both to the same tenant."
    }
}
