function Test-MtCisaBlockDeviceCodeFlow {
    <#
    .SYNOPSIS
    Checks whether an enabled Conditional Access policy blocks device code flow for all users and resources.

    .DESCRIPTION
    User and group exclusions must resolve to configured emergency access principals.
    Role, guest and application exclusions leave gaps in the required scope.

    .EXAMPLE
    Test-MtCisaBlockDeviceCodeFlow
    #>
    [MaesterTest(
        Id = 'CISA.MS.AAD.3.9',
        Title = 'Device code authentication SHOULD be blocked.',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.004', 'T1528', 'T1566'),
        Control = 'cisa-scuba:MS.AAD.3.9',
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Emergency access accounts and groups allowed as exclusions.
        [MaesterParameter(Setting = 'EmergencyAccessAccounts')]
        [object[]] $EmergencyAccessAccounts = @()
    )

    try {
        $policies = Get-MtConditionalAccessPolicy -ErrorAction Stop
    } catch {
        if ($_.Exception.Response.StatusCode -in 401, 403 -or $_.Exception.StatusCode -in 401, 403) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result 'Microsoft Graph denied access to Conditional Access policies.'
            return $null
        }
        throw
    }

    $passed = $false
    $resolutionError = $null
    $undecided = $false
    $resolved = $false
    $rows = foreach ($policy in $policies) {
        $users = $policy.conditions.users
        $apps = $policy.conditions.applications
        $flows = (@($policy.conditions.authenticationFlows.transferMethods) -join ',') -split ','
        if ($policy.state -ne 'enabled' -or 'block' -notin $policy.grantControls.builtInControls -or
            'All' -notin $users.includeUsers -or 'All' -notin $apps.includeApplications -or
            'deviceCodeFlow' -notin @($flows | ForEach-Object { $_.Trim() })) { continue }

        $gaps = [System.Collections.Generic.List[string]]::new()
        if ($users.excludeRoles) { $gaps.Add("Roles: $($users.excludeRoles -join ', ')") }
        if ($users.excludeGuestsOrExternalUsers) { $gaps.Add("Guests or external users ($($users.excludeGuestsOrExternalUsers.guestOrExternalUserTypes))") }
        if ($apps.excludeApplications) { $gaps.Add("Applications: $($apps.excludeApplications -join ', ')") }
        if ($apps.applicationFilter) { $gaps.Add("Application filter: $($apps.applicationFilter.rule)") }

        # An all-users, all-resources assignment can still be limited to certain sign-ins.
        if (-not $gaps.Count) {
            foreach ($problem in (Get-MtCisConditionalAccessScopeProblem -Policy $policy -TargetedCondition AuthenticationFlows)) {
                $gaps.Add($problem)
            }
        }

        if ($users.excludeUsers -or $users.excludeGroups) {
            if (-not $resolved) {
                try {
                    $allowed = @(Get-MtEmergencyAccessAccount -Account $EmergencyAccessAccounts -ErrorAction Stop)
                } catch { $resolutionError = $_ }
                $resolved = $true
            }
            if ($resolutionError) {
                if (-not $gaps.Count) { $undecided = $true }
                $gaps.Add('Could not resolve the configured emergency access accounts.')
            } else {
                $unexpectedUsers = @($users.excludeUsers | Where-Object { $_ -and $_ -notin $allowed.ObjectId })
                $unexpectedGroups = @($users.excludeGroups | Where-Object { $_ -and $_ -notin $allowed.ObjectId })
                if ($unexpectedUsers.Count) { $gaps.Add("Users: $($unexpectedUsers -join ', ')") }
                if ($unexpectedGroups.Count) { $gaps.Add("Groups: $($unexpectedGroups -join ', ')") }
            }
        }

        $detail = if ($gaps.Count) { Get-MtSafeMarkdown ($gaps -join '. ') } else { $passed = $true; 'None' }
        "| $(Get-MtSafeMarkdown $policy.displayName) | $detail |"
    }

    if (-not $passed -and $undecided) { throw $resolutionError }
    $message = if ($passed) {
        'Well done. At least one enabled policy blocks device code flow for all users and resources with no unapproved exclusions in the settings checked.'
    } else {
        'No enabled policy blocks device code flow across the required scope.'
    }
    if ($rows) {
        $message += "`n`n| Policy | Unapproved exclusions or scope limits |`n| --- | --- |`n" + ($rows -join "`n")
        if (-not $passed) {
            $message += "`n`nRemove scope limits and unapproved exclusions. List only emergency access users or groups in ``EmergencyAccessAccounts``."
        }
    }
    Add-MtTestResultDetail -Result $message
    return $passed
}
