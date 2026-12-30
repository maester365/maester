function Test-MtCheckMT1031 {
    <#
    .SYNOPSIS
    Privileged role on Control Plane are managed by PIM only.

    .DESCRIPTION
    Runs the shared check Test-MtPimAlertsExists with -AlertId RolesAssignedOutsidePimAlert -FilteredAccessLevel ControlPlane.
    #>
    [MaesterTest(
        Id = 'MT.1031',
        Title = 'Privileged role on Control Plane are managed by PIM only.',
        Product = 'entra',
        Feature = 'privileged-identity-management',
        Area = 'privileged-access',
        ResourceType = 'DirectoryRole',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Medium',
        Mitre = 'T1098.003',
        Control = ('nist-800-53-r5:AC-2(7)', 'nist-800-53-r5:AC-6(5)'),
        Service = 'Graph',
        License = 'AAD_PREMIUM_P2',
        Author = 'Cloud-Architekt',
        Contributor = ('f-bader', 'merill', 'thomas-s-schmidt', 'nathanmcnulty')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Emergency access (break glass) accounts and groups, from the EmergencyAccessAccounts setting.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    $check = Test-MtPimAlertsExists -AlertId 'RolesAssignedOutsidePimAlert' -FilteredAccessLevel 'ControlPlane' -EmergencyAccessAccounts $EmergencyAccessAccounts
    if ($null -eq $check) { return $null }
    # Passed when the PIM alert is not active or has no affected items after filtering.
    return ($check.isActive -eq $false -or $check.numberOfAffectedItems -eq '0')
}
