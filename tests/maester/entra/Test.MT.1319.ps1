function Test-MtPimAuthenticationContext {
    <#
    .SYNOPSIS
    Authentication contexts required to activate PIM roles should be enforced by Conditional Access.

    .DESCRIPTION
    Checks whether enabled Conditional Access policies cover the eligible users of each Microsoft Entra
    role that requires an authentication context for activation. The report shows the configured controls
    and notes when PIM falls back to multifactor authentication because no policy targets the context.

    .EXAMPLE
    Invoke-MtTest -Id MT.1319

    .LINK
    https://maester.dev/docs/tests/MT.1319
    #>
    [MaesterTest(
        Id                 = 'MT.1319',
        Title              = 'Authentication contexts required to activate PIM roles should be enforced by Conditional Access.',
        Product            = 'entra',
        Feature            = 'privileged-identity-management',
        Area               = 'privileged-access',
        ResourceType       = 'DirectoryRole',
        Severity           = 'Medium',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = 'T1078.004',
        Service            = 'Graph',
        License            = ('AAD_PREMIUM_P2', 'Entra_Identity_Governance'),
        Author             = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Emergency access (break glass) accounts and groups. Checks of Conditional Access, privileged roles and sign-in activity treat them as the exception they are.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    # Use the same cached policy inventory as MT.1314.
    try {
        $assignments = @(Invoke-MtGraphRequest -RelativeUri 'policies/roleManagementPolicyAssignments' `
            -Filter "scopeId eq '/' and scopeType eq 'DirectoryRole'" -QueryParameters @{ '$expand' = 'policy($expand=rules)' } -ErrorAction Stop)
    } catch {
        if ($_.ErrorDetails.Message -notmatch 'AadPremiumLicenseRequired') { throw }
        Add-MtTestResultDetail -SkippedBecause NotLicensedEntraIDP2OrGovernance
        return $null
    }
    if (!$assignments.Count) { throw 'No Entra role policies were returned.' }
    $contexts = @{}
    foreach ($assignment in $assignments) {
        if (!$assignment.policy.rules) { throw 'The Entra role policy rules could not be read.' }
        foreach ($rule in $assignment.policy.rules) {
            if ($rule.id -ne 'AuthenticationContext_EndUser_Assignment') { continue }
            if ($rule.isEnabled -isnot [bool]) { throw 'Missing authentication context rule state.' }
            if (!$rule.isEnabled) { continue }
            if (!$assignment.roleDefinitionId -or [string]::IsNullOrWhiteSpace($rule.claimValue)) { throw 'Missing role or authentication context.' }
            $contexts[[string]$assignment.roleDefinitionId] = $rule.claimValue
        }
    }
    if (!$contexts.Count) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable -Result 'No Entra role requires an authentication context for activation.'
        return $null
    }

    $roles = @{}
    foreach ($role in Get-MtRole) { $roles[[string]$role.id] = $role.displayName }
    try {
        $policies = @(Get-MtConditionalAccessPolicy -ErrorAction Stop)
        $plansUnknown = [bool](Get-MtSession).CaPlanReadWarning
    } catch {
        $policies = @(Get-MtConditionalAccessPolicy -StandaloneOnly -ErrorAction Stop)
        $plansUnknown = $true
    }

    # An unreadable group is different from a group with no members.
    $groups = @{}
    $inGroup = {
        param($Ids, $UserId)
        $unknown = $false
        foreach ($id in $Ids) {
            if (!$groups.ContainsKey($id)) {
                try {
                    $members = @(Invoke-MtGraphRequest -RelativeUri "groups/$id/transitiveMembers" -ApiVersion v1.0 -Select id -ErrorAction Stop)
                    if ($members | Where-Object { !$_.id }) { throw 'Missing group member ID.' }
                    $groups[$id] = @($members.id)
                } catch { $groups[$id] = $null }
            }
            if ($null -eq $groups[$id]) { $unknown = $true }
            elseif ($UserId -in $groups[$id]) { return $true }
        }
        if (!$unknown) { return $false }
    }
    $emergencyUnknown = $false
    try { $emergency = @(Get-MtEmergencyAccessAccount -Account $EmergencyAccessAccounts -ErrorAction Stop) }
    catch { $emergencyUnknown = $true; $emergency = @() }
    $emergencyGroups = @($emergency | Where-Object Type -eq group | ForEach-Object ObjectId)

    # Roles do not establish inclusion before activation. A different policy can still cover this person.
    $coverage = {
        param($Policy, $Id)
        $users = $Policy.conditions.users
        if (!$users) { return 'Unknown' }
        $included = 'All' -in $users.includeUsers -or $Id -in $users.includeUsers
        if (!$included) { $included = & $inGroup $users.includeGroups $Id }
        if (!$included -and ($users.includeGuestsOrExternalUsers -or 'GuestsOrExternalUsers' -in $users.includeUsers)) { return 'Unknown' }
        if ($included -eq $false) { return 'Outside' }
        $excluded = $Id -in $users.excludeUsers
        if (!$excluded) { $excluded = & $inGroup $users.excludeGroups $Id }
        if ($excluded) { return 'Excluded' }
        if ($null -eq $included -or $null -eq $excluded -or $users.excludeRoles -or
            $users.excludeGuestsOrExternalUsers -or 'GuestsOrExternalUsers' -in $users.excludeUsers) { return 'Unknown' }
        if ($limits[$Policy.id]) { return 'Limited' }
        return 'Covered'
    }
    $failed = $review = $false
    $rows = foreach ($roleId in $contexts.Keys | Sort-Object) {
        $context = $contexts[$roleId]
        $targets = @($policies | Where-Object { $context -in $_.conditions.applications.includeAuthenticationContextClassReferences })
        $enabled = @($targets | Where-Object state -eq enabled)
        $limits = @{}
        $details = foreach ($policy in $targets) {
            # The context replaces an application target. Check the user scope separately.
            $limits[$policy.id] = @(Get-MtCisConditionalAccessScopeProblem -Policy $policy -Users AssignedAdministratorRoles -Applications @())
            $grant = $policy.grantControls
            $controls = @($grant.builtInControls) + @($grant.authenticationStrength.displayName) + @($grant.customAuthenticationFactors)
            if ($grant.termsOfUse) { $controls += 'terms of use' }
            if ($policy.sessionControls) {
                # Plan rules keep these controls in a hashtable.
                $controls += @(([pscustomobject]$policy.sessionControls).PSObject.Properties | Where-Object { $_.Value.isEnabled } | ForEach-Object Name)
            }
            $label = ($controls | Where-Object { $_ }) -join ', '
            if (!$label) { $label = 'No controls listed' }
            $limitsText = if ($limits[$policy.id]) { ' / ' + ($limits[$policy.id] -join ', ') }
            Get-MtSafeMarkdown "$($policy.displayName) ($($policy.state), $label)$limitsText"
        }
        $notes = [System.Collections.Generic.List[string]]::new()
        $missing = [System.Collections.Generic.List[string]]::new()
        # An unreadable plan may add coverage, but cannot undo coverage already proved.
        $uncertain = $plansUnknown -and !$enabled.Count
        if ($plansUnknown) { $notes.Add('Policy plans could not be verified.') }

        if (!$targets.Count) {
            if (!$plansUnknown) { $notes.Add('PIM falls back to MFA. Finish configuring the context.') }
        } elseif (!$enabled.Count) {
            if (!$plansUnknown) { $failed = $true; $notes.Add('No policy targeting this context is enabled.') }
        } else {
            $roleOnly = @($enabled | Where-Object {
                $scope = $_.conditions.users
                $scope.includeRoles -and !$scope.includeGroups -and !($scope.includeUsers | Where-Object { $_ -ne 'None' }) -and !$scope.includeGuestsOrExternalUsers
            })
            $principals = $people = @()
            $recoverMembers = $false
            try {
                # Get-MtRoleMember uses this same cached request but omits unresolved principals.
                $eligibility = Get-MtDirectoryRoleAssignment -RoleId $roleId -MemberStatus Eligible -ExpandPrincipal -ErrorAction Stop
                $principals = @($eligibility.Assignments | ForEach-Object principal)
                if (!$eligibility.EligibleChecked -or ($eligibility.Assignments | Where-Object { !$_.principal.id -or !$_.principal.'@odata.type' })) { $uncertain = $true }
                $people = @(Get-MtRoleMember -RoleId $roleId -MemberStatus Eligible -ErrorAction Stop)
            } catch {
                $uncertain = $true
                $people = $principals
                $recoverMembers = $true
            }
            # Get-MtRoleMember skips missing groups and stops on a denied group. Check each cached read
            # independently so that a failure cannot hide an uncovered user in a different group.
            foreach ($group in $principals | Where-Object '@odata.type' -eq '#microsoft.graph.group') {
                try {
                    $members = @(Invoke-MtGraphRequest -RelativeUri "groups/$($group.id)/members" -ApiVersion v1.0 -ErrorAction Stop)
                    if ($members | Where-Object { !$_.id -or !$_.'@odata.type' }) { $uncertain = $true }
                    if ($recoverMembers) { $people += $members }
                } catch { $uncertain = $true }
            }
            $users = @($people | Where-Object { $_.'@odata.type' -eq '#microsoft.graph.user' -and $_.id } | Sort-Object id -Unique)
            if ($roleOnly.Count -eq $enabled.Count) {
                # A plan that could not be read may still cover the users.
                if ($plansUnknown) { $uncertain = $true } else { $failed = $true }
                $notes.Add('Only roles are targeted. The user does not yet hold the role being activated.')
            } elseif (!$users.Count -and !$uncertain) {
                $notes.Add('No user is currently eligible.')
            }
            foreach ($person in $users) {
                $outcomes = foreach ($policy in $enabled) { & $coverage $policy $person.id }
                if ('Covered' -in $outcomes) { continue }
                if ('Excluded' -in $outcomes) {
                    $excepted = $person.id -in $emergency.ObjectId
                    if (!$excepted) { $excepted = & $inGroup $emergencyGroups $person.id }
                    if ($excepted) {
                        $notes.Add('A declared emergency access account is excluded.')
                        continue
                    }
                    if ($emergencyUnknown -or $null -eq $excepted) { $uncertain = $true; continue }
                }
                if ($plansUnknown -or 'Unknown' -in $outcomes -or 'Limited' -in $outcomes) { $uncertain = $true; continue }
                $missing.Add((Get-MtSafeMarkdown ($person.displayName ?? $person.userPrincipalName ?? $person.id)))
            }
            if ($missing.Count) { $failed = $true }
        }
        if ($uncertain) {
            $review = $true
            $notes.Add('Review eligibility, group membership and policy conditions.')
        }
        $names = ($missing | Select-Object -First 10) -join ', '
        if ($missing.Count -gt 10) { $names += " and $($missing.Count - 10) more" }
        $roleName = Get-MtSafeMarkdown ($roles[$roleId] ?? $roleId)
        "| $roleName | $(Get-MtSafeMarkdown $context) | $($details -join '<br>') | $names | $(($notes | Select-Object -Unique) -join ' ') |"
    }
    $table = "`n`n| Role | Context | Policies (state, controls) | Uncovered users | Notes |`n|---|---|---|---|---|`n" + ($rows -join "`n")
    if ($failed) {
        Add-MtTestResultDetail -Result ("An activation context lacks an enabled policy or leaves eligible users uncovered." + $table)
        return $false
    }
    if ($review) {
        Add-MtTestResultDetail -Result ("Maester could not confirm coverage for every eligible user." + $table) -Investigate
        return $null
    }
    Add-MtTestResultDetail -Result ("Well done. Eligible users are covered by enabled policies, the PIM fallback, or a declared emergency access exception." + $table)
    return $true
}
