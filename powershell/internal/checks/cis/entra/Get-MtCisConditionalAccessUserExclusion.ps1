function Get-MtCisConditionalAccessUserExclusion {
    <#
    .SYNOPSIS
        Describes the users, groups and guest or external user types that a Conditional Access policy excludes.

    .DESCRIPTION
        CIS asks that user and group exclusions are documented and reviewed. The CIS checks do not evaluate them, so they
        show them as information. Returns 'None' when the policy excludes no user, no group and no guest or external user type.

    .PARAMETER Policy
        A Conditional Access policy as returned by Get-MtConditionalAccessPolicy.

    .EXAMPLE
        Get-MtCisConditionalAccessUserExclusion -Policy $policy

        Returns for example 'users: <user id>; groups: <group id>; guests: b2bCollaborationGuest (all external tenants)'.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object] $Policy
    )

    $users = @($Policy.conditions.users.excludeUsers | Where-Object { $_ })
    $groups = @($Policy.conditions.users.excludeGroups | Where-Object { $_ })
    $parts = @()
    if ($users.Count -gt 0) { $parts += "users: $($users -join ', ')" }
    if ($groups.Count -gt 0) { $parts += "groups: $($groups -join ', ')" }
    $guests = $Policy.conditions.users.excludeGuestsOrExternalUsers
    $guestTypes = @(([string]$guests.guestOrExternalUserTypes) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($guestTypes.Count -gt 0) {
        $tenants = if ($guests.externalTenants.membershipKind -eq 'enumerated') { "tenants: $(@($guests.externalTenants.members | Where-Object { $_ }) -join ', ')" } else { 'all external tenants' }
        $parts += "guests: $($guestTypes -join ', ') ($tenants)"
    }

    if ($parts.Count -eq 0) { return 'None' }
    return $parts -join '; '
}
