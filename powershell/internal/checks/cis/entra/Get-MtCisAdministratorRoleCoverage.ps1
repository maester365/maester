function Get-MtCisAdministratorRoleCoverage {
    <#
    .SYNOPSIS
        Returns which assigned administrators a Conditional Access policy does not cover.

    .DESCRIPTION
        Uses the scope from Get-MtCisAssignedAdministratorScope. Every built-in role with a tenant-wide assignment must be in
        conditions.users.includeRoles. Every holder of a custom or scoped role must be included through includeUsers (by
        ID, or All) or includeGroups: a group that holds the role is included by its own ID, and a user is also covered
        as a direct or transitive member of an included group. When the members of an included group cannot be read, a
        user that is not covered otherwise is returned under Unverified instead of Problems. An included group that is not
        found (deleted, or a partner group) has no members.

    .PARAMETER Policy
        A Conditional Access policy as returned by Get-MtConditionalAccessPolicy.

    .PARAMETER Scope
        The result of Get-MtCisAssignedAdministratorScope.

    .EXAMPLE
        Get-MtCisAdministratorRoleCoverage -Policy $policy -Scope (Get-MtCisAssignedAdministratorScope)

        Returns Problems and Unverified, both empty when the policy covers every assigned administrator.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [object] $Policy,

        [Parameter(Mandatory)]
        [object] $Scope
    )

    $users = $Policy.conditions.users
    $includeRoles = @($users.includeRoles | Where-Object { $_ })
    $includeUsers = @($users.includeUsers | Where-Object { $_ })
    $includeGroups = @($users.includeGroups | Where-Object { $_ })
    $problems = [System.Collections.Generic.List[string]]::new()
    $unverified = [System.Collections.Generic.List[string]]::new()

    $missingRoles = @($Scope.RoleIds | Where-Object { $includeRoles -notcontains $_ } | ForEach-Object { Get-MtSafeMarkdown -Text ([string]$Scope.RoleNames[$_]) })
    if ($missingRoles.Count -gt 0) { $problems.Add("administrative roles not included: $($missingRoles -join ', ')") }

    # Members of the included groups, read once per group (the Graph cache keeps them for the session).
    $groupMembers = @{}
    $unreadableGroups = [System.Collections.Generic.List[string]]::new()
    $missingPrincipals = [System.Collections.Generic.List[string]]::new()
    foreach ($principal in @($Scope.Principals)) {
        if ($includeUsers -contains 'All' -or $includeUsers -contains $principal.Id -or $includeGroups -contains $principal.Id) { continue }
        $covered = $false
        $unknown = $false
        if ($principal.Type -eq '#microsoft.graph.user') {
            foreach ($groupId in $includeGroups) {
                if (-not $groupMembers.ContainsKey($groupId)) {
                    try {
                        # 999 per page (Graph's maximum, default 100): a large included group is read in a tenth of the requests.
                        $groupMembers[$groupId] = @(Invoke-MtGraphRequest -RelativeUri "groups/$groupId/transitiveMembers" -ApiVersion v1.0 -Select id -QueryParameters @{ '$top' = '999' } -ErrorAction Stop | ForEach-Object { [string]$_.id })
                    } catch {
                        # A group that no longer exists (or a partner group assigned through GDAP) includes nobody.
                        if (Test-MtGraphNotFoundError -ErrorRecord $_) {
                            Write-Verbose "Group $groupId was not found; it includes no role holder."
                            $groupMembers[$groupId] = @()
                            continue
                        }
                        Write-Verbose "Could not read the members of group $($groupId): $($_.Exception.Message)"
                        $groupMembers[$groupId] = $null
                        if (-not $unreadableGroups.Contains($groupId)) { $unreadableGroups.Add($groupId) }
                    }
                }
                if ($null -eq $groupMembers[$groupId]) { $unknown = $true; continue }
                if ($groupMembers[$groupId] -contains $principal.Id) { $covered = $true; break }
            }
        }
        if ($covered) { continue }
        # Names and roles are tenant data that the checks write into Markdown.
        $label = "$(Get-MtSafeMarkdown -Text ([string]$principal.Name)) ($(Get-MtSafeMarkdown -Text ([string]$principal.Role)))"
        if ($unknown) { $unverified.Add($label) } else { $missingPrincipals.Add($label) }
    }
    if ($missingPrincipals.Count -gt 0) { $problems.Add("role holders not included: $($missingPrincipals -join ', ')") }

    [pscustomobject]@{
        Problems         = [string[]]$problems.ToArray()
        Unverified       = [string[]]$unverified.ToArray()
        UnreadableGroups = [string[]]$unreadableGroups.ToArray()
    }
}
