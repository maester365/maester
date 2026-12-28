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
    $anonymousLinkTypes = @('None', 'View', 'Edit', 'ViewUpload')
    $names = @{
        SharingCapability              = $sharingCapabilities
        OneDriveSharingCapability      = $sharingCapabilities
        DefaultSharingLinkType         = @('None', 'Direct', 'Internal', 'AnonymousAccess')
        DefaultLinkPermission          = @('None', 'View', 'Edit')
        FileAnonymousLinkType          = $anonymousLinkTypes
        FolderAnonymousLinkType        = $anonymousLinkTypes
        SharingDomainRestrictionMode   = @('None', 'AllowList', 'BlockList')
        ConditionalAccessPolicy        = @('AllowFullAccess', 'AllowLimitedAccess', 'BlockAccess', 'AuthenticationContext')
        MarkNewFilesSensitiveByDefault = @('AllowExternalSharing', 'BlockExternalSharing')
    }
    # SharingScope starts at -1 (Uninitialized: the service follows DefaultSharingLinkType).
    $scopes = @{ -1 = 'Uninitialized'; 0 = 'Anyone'; 1 = 'Organization'; 2 = 'SpecificPeople' }
    foreach ($name in 'CoreDefaultShareLinkScope', 'OneDriveDefaultShareLinkScope', 'CoreLoopDefaultSharingLinkScope', 'OneDriveLoopDefaultSharingLinkScope') {
        $names[$name] = $scopes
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
        if ($null -eq $value -or $value -is [bool] -or -not [int]::TryParse([string]$value, [ref]$number)) { continue }
        $known = $names[$name]
        if ($known -is [hashtable]) {
            if ($known.ContainsKey($number)) { $result[$name] = $known[$number] }
        } elseif ($number -ge 0 -and $number -lt $known.Count) {
            $result[$name] = $known[$number]
        }
    }
    return [pscustomobject]$result
}
