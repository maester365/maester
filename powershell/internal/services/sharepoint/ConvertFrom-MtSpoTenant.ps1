function ConvertFrom-MtSpoTenant {
    <#
    .SYNOPSIS
    Shapes the tenant settings that _api/SPO.Tenant returns like Get-PnPTenant's output.

    .DESCRIPTION
    The REST API sends the sharing settings as numbers and names a few properties differently. Get-PnPTenant
    returns enum values, which compare equal to their names ('Disabled', 'View'), so the checks written for it
    compare these names. This turns each number into the same name, adds the PnP property names that the REST
    API spells differently (OneDriveSharingCapability is ODBSharingCapability), and keeps every other property
    as the API sent it. A number with no known name is kept as the number.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [object] $Tenant
    )

    # The values of the SharePoint enums (Microsoft.Online.SharePoint.TenantManagement and TenantAdministration).
    $sharingCapabilities = @('Disabled', 'ExternalUserSharingOnly', 'ExternalUserAndGuestSharing', 'ExistingExternalUserSharingOnly')
    $names = @{
        SharingCapability            = $sharingCapabilities
        OneDriveSharingCapability    = $sharingCapabilities
        DefaultSharingLinkType       = @('None', 'Direct', 'Internal', 'AnonymousAccess')
        DefaultLinkPermission        = @('None', 'View', 'Edit')
        FileAnonymousLinkType        = @('None', 'View', 'Edit')
        FolderAnonymousLinkType      = @('None', 'View', 'Edit')
        SharingDomainRestrictionMode = @('None', 'AllowList', 'BlockList')
    }
    $renamed = @{ OneDriveSharingCapability = 'ODBSharingCapability' }

    $result = [ordered]@{}
    foreach ($property in $Tenant.PSObject.Properties) { $result[$property.Name] = $property.Value }
    foreach ($name in $renamed.Keys) {
        if (-not $result.Contains($name) -and $result.Contains($renamed[$name])) { $result[$name] = $result[$renamed[$name]] }
    }
    foreach ($name in $names.Keys) {
        if (-not $result.Contains($name)) { continue }
        $value = $result[$name]
        $number = 0
        if ($null -ne $value -and $value -isnot [bool] -and [int]::TryParse([string]$value, [ref]$number) -and
            $number -ge 0 -and $number -lt $names[$name].Count) {
            $result[$name] = $names[$name][$number]
        }
    }
    return [pscustomobject]$result
}
