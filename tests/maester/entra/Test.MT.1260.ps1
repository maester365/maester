function Test-MtEntraUnremediatedHighRiskUser {
    <#
    .SYNOPSIS
    Finds users that Entra ID Protection rates high risk and that nobody has remediated.
    .DESCRIPTION
    Entra ID Protection flags users it believes are compromised and assigns a risk level and a
    risk state. A flag only clears when someone remediates it (password reset) or an admin
    dismisses or confirms-safe it. This check reports users whose risk level is high and whose
    risk state still shows active, unremediated risk, so an admin can act on flags that have been
    left sitting. If a reported user holds a privileged directory role, it is listed first
    with its roles. It reads risk only; it never changes a user's risk state.
    .EXAMPLE
    Test-MtEntraUnremediatedHighRiskUser
    .LINK
    https://maester.dev/docs/commands/Test-MtEntraUnremediatedHighRiskUser
    .LINK
    https://learn.microsoft.com/graph/api/resources/riskyuser?view=graph-rest-1.0
    #>
    [MaesterTest(
        Id = 'MT.1260',
        Title = 'High-risk users should not be left unremediated in Entra ID Protection.',
        Product = 'entra',
        Feature = 'identity-protection',
        Area = 'logging-and-detection',
        ResourceType = 'User',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1078.004',
        Control = ('nist-800-53-r5:AC-2(12)', 'nist-800-53-r5:IR-4'),
        Cloud = ('Commercial', 'GCC', 'GCCHigh', 'DoD'),
        Service = 'Graph',
        License = 'AAD_PREMIUM_P2',
        Permission = ('Graph:Scope:IdentityRiskyUser.Read.All', 'Graph:Scope:RoleManagement.Read.Directory|Graph:Scope:RoleManagement.Read.All', 'Graph:Scope:GroupMember.Read.All|Graph:Scope:Directory.Read.All'),
        Lifecycle = 'Preview',
        Author = 'Dfrank77'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Also call out indirectly privileged users, from the IncludeIndirectlyPrivilegedUsers setting.
        [MaesterParameter(Setting = 'IncludeIndirectlyPrivilegedUsers')]
        [bool] $IncludeIndirectlyPrivilegedUsers = $true
    )

    # Deleted users can stay in the risk report, but a deleted account cannot sign in and leaves nothing to act on, so it is not reported.
    # Active, unremediated risk states. A flag an admin has handled moves to 'remediated',
    # 'dismissed', 'confirmedSafe' or 'none'; those are intentionally excluded.
    # 'confirmedCompromised' MUST be treated as unremediated alongside 'atRisk' -- confirming a
    # user compromised does not clear the risk, and the confirmCompromised API (the documented
    # way to simulate risk for testing) lands users in exactly this state.
    $UnremediatedStates = @('atRisk', 'confirmedCompromised')

    Write-Verbose 'Reading high-risk users from Entra ID Protection.'
    # Filter riskLevel server-side only. The riskState set is applied client-side on purpose:
    # Graph rejects some compound / 'or' / 'in' filter shapes on this endpoint, so a single-property
    # filter is the reliable shape, and the state list is tiny to post-filter.
    try {
        $HighRiskUsers = @(
            Invoke-MtGraphRequest -ApiVersion 'v1.0' `
                -RelativeUri 'identityProtection/riskyUsers' `
                -Filter "riskLevel eq 'high'" `
                -Select @('id', 'isDeleted', 'userPrincipalName', 'userDisplayName', 'riskLevel', 'riskState', 'riskDetail', 'riskLastUpdatedDateTime')
        )
    } catch {
        if ($_.Exception.Message -match '(?i)403|Forbidden|Authorization_RequestDenied') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
            return $null
        }
        throw
    }

    $Unremediated = @(
        $HighRiskUsers | Where-Object { $UnremediatedStates -contains [string]$_.riskState -and $_.isDeleted -ne $true }
    )
    Write-Verbose "Found $($HighRiskUsers.Count) high-risk user(s); $($Unremediated.Count) unremediated."

    if ($Unremediated.Count -eq 0) {
        Add-MtTestResultDetail -Result (
            'Well done. No high-risk users are left unremediated in Entra ID Protection.'
        )
        return $true
    }

    # Privileged users at risk are listed first with their roles (#2518). Roles are only read when
    # there is something to report, so a clean tenant makes no extra Graph calls. The role lookup is extra
    # detail: if it fails, the unremediated users are still reported, with a note.
    $PrivilegedRolesByUser = @{}
    $RoleNote = ''
    try {
        $PrivilegedResult = Get-MtPrincipalPrivilegedRole -PrincipalId @($Unremediated | ForEach-Object { [string]$_.id })
        $PrivilegedRolesByUser = $PrivilegedResult.RolesByPrincipal
        if (!$PrivilegedResult.EligibleChecked) {
            $RoleNote = "`n`nNote: PIM-eligible role assignments were not checked because they need " +
                'Microsoft Entra ID P2 or Governance. Only active role assignments were checked.'
        }
        if (!$PrivilegedResult.GroupsChecked) {
            $RoleNote += "`n`nNote: Role-assignable groups could not all be read, so privileged roles held through a group may be missing."
        }
    } catch {
        Write-Verbose "Could not read directory role assignments: $($_.Exception.Message)"
        $PrivilegedRolesByUser = @{}
        $RoleNote = "`n`nNote: Directory role assignments could not be read, so privileged users were not identified."
    }

    # Users with no privileged role who can obtain one are privileged users too.
    if ($IncludeIndirectlyPrivilegedUsers) {
        try {
            $Indirect = Get-MtIndirectPrivilegedUser
            foreach ($Item in $Unremediated) {
                $UserId = [string]$Item.id
                if (-not $PrivilegedRolesByUser.ContainsKey($UserId) -and $Indirect.Users.ContainsKey($UserId)) {
                    $PrivilegedRolesByUser[$UserId] = @("Indirect: $($Indirect.Users[$UserId].Summary)")
                }
            }
            if (-not $Indirect.Complete) {
                $RoleNote += "`n`nNote: Some indirectly privileged users may be missing, because Microsoft Graph did not return every owner, group member or role needed to find them."
            }
        } catch {
            Write-Verbose "Could not read indirectly privileged users: $($_.Exception.Message)"
            $RoleNote += "`n`nNote: Indirectly privileged users could not be identified."
        }
    }

    # Privileged users first, then by user principal name.
    $Sorted = @(
        $Unremediated | Sort-Object -Property @{ Expression = { -not $PrivilegedRolesByUser.ContainsKey([string]$_.id) } }, userPrincipalName
    )
    $PrivilegedCount = @($Unremediated | Where-Object { $PrivilegedRolesByUser.ContainsKey([string]$_.id) }).Count

    $Result = "Found $($Unremediated.Count) high-risk user(s) with unremediated risk."
    if ($PrivilegedCount -gt 0) {
        $Result += " $PrivilegedCount of them are privileged users and are listed first."
    }
    $Result += "`n`n| User | User principal name | Risk state | Risk detail | Risk last updated | Privileged through |"
    $Result += "`n| --- | --- | --- | --- | --- | --- |"
    foreach ($Item in $Sorted) {
        $DisplayName = [string]$Item.userDisplayName
        if ([string]::IsNullOrWhiteSpace($DisplayName)) { $DisplayName = '(unnamed)' }
        $DisplayName = Get-MtSafeMarkdown $DisplayName
        $Upn = Get-MtSafeMarkdown ([string]$Item.userPrincipalName)
        $State = [string]$Item.riskState
        $Detail = Get-MtSafeMarkdown ([string]$Item.riskDetail)
        $UpdatedDate = $Item.riskLastUpdatedDateTime -as [datetime]
        $Updated = if ($UpdatedDate) { $UpdatedDate.ToUniversalTime().ToString('yyyy-MM-dd') } else { 'Unknown' }
        $Roles = if ($PrivilegedRolesByUser.ContainsKey([string]$Item.id)) {
            Get-MtSafeMarkdown ($PrivilegedRolesByUser[[string]$Item.id] -join ', ')
        } else { 'None' }
        $Result += "`n| $DisplayName | $Upn | $State | $Detail | $Updated | $Roles |"
    }
    $Result += $RoleNote

    # Each risky user also appears on the report's Affected objects page; the table above stays as it is.
    $AffectedUsers = @(
        $Sorted | ForEach-Object {
            [pscustomobject]@{ id = [string]$_.id; displayName = [string]$_.userDisplayName; userPrincipalName = [string]$_.userPrincipalName }
        }
    )
    Add-MtTestResultDetail -Result $Result -GraphObjects $AffectedUsers -GraphObjectType IdentityProtection
    return $false
}
