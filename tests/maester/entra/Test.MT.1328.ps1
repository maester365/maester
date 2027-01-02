function Test-MtIndirectPrivilegedUser {
    <#
    .SYNOPSIS
    Users who can obtain a privileged role without holding one should be reviewed.

    .DESCRIPTION
    Lists indirectly privileged users: users with no privileged directory role who own a privileged application,
    hold a role limited to one, or own or are eligible members of a role-assignable group that holds a privileged
    role. Each can make themselves Global Administrator.

    .EXAMPLE
    Invoke-MtTest -Id MT.1328

    .LINK
    https://maester.dev/docs/tests/MT.1328
    #>
    [MaesterTest(
        Id                 = 'MT.1328',
        Title              = 'Users who can obtain a privileged role without holding one should be reviewed.',
        Product            = 'entra',
        Feature            = 'roles',
        Area               = 'privileged-access',
        ResourceType       = 'User',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = ('T1098.001', 'T1098.003', 'T1078.004'),
        Control            = 'nist-800-53-r5:AC-6',
        Service            = 'Graph',
        Author             = 'merill'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Emergency access (break glass) accounts and groups, from the EmergencyAccessAccounts setting.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    $indirect = Get-MtIndirectPrivilegedUser -EmergencyAccessAccounts $EmergencyAccessAccounts
    $users = @($indirect.Users.Values | Sort-Object UserPrincipalName, Id)

    $notes = "`n`nPaths checked: owners of privileged applications, roles limited to a privileged application, owners of role-assignable groups that hold a privileged role, and eligible members and owners of those groups in PIM for Groups."
    if (-not $indirect.Complete) {
        $notes += "`n`nSome indirectly privileged users may be missing, because Microsoft Graph did not return every owner, group member or role needed to find them."
    }
    if (-not $indirect.EligibleGroupsChecked) {
        $notes += "`n`nEligible members and owners of role-assignable groups in PIM for Groups were not checked. Reading them needs the PrivilegedEligibilitySchedule.Read.AzureADGroup permission and Microsoft Entra ID P2 or Governance."
    }

    if ($users.Count -eq 0) {
        Add-MtTestResultDetail -Result ("Well done. No user can obtain a privileged role without holding one." + $notes)
        return $true
    }

    $table = "| User | Path to Global Administrator | How to close it |`n| --- | --- | --- |`n"
    foreach ($user in $users) {
        $userLink = Get-GraphObjectMarkdown -GraphObjects ([pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = $user.Id; displayName = ($user.UserPrincipalName ?? $user.DisplayName ?? $user.Id) }) -AsPlainTextLink
        foreach ($path in $user.Paths) {
            $steps = ($path.Steps | ForEach-Object { Get-MtSafeMarkdown $_ }) -join ' → '
            $table += "| $userLink | $steps | $(Get-MtSafeMarkdown $path.Fix) |`n"
        }
    }
    $message = "$($users.Count) user(s) hold no privileged role but can obtain one. Each is effectively a privileged user: treat them as an administrator, or remove the access.`n`n$table"
    Add-MtTestResultDetail -Result ($message + $notes)
    return $false
}
