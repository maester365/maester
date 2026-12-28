function Test-MtAppCredentialRestriction {
    <#
    .SYNOPSIS
    Checks a credential restriction for both default scopes and any assigned custom overrides.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('passwordAddition', 'passwordLifetime', 'asymmetricKeyLifetime')]
        [string]$Restriction,
        [int]$MaxDays,
        [switch]$AllowPasswordBlock
    )

    $graph = @{ ApiVersion = 'beta'; IncludeUnknownEnumMembers = $true; ErrorAction = 'Stop' }
    $types = if ($AllowPasswordBlock) { 'passwordAddition', $Restriction } else { $Restriction }
    $collection = if ($Restriction -eq 'asymmetricKeyLifetime') { 'keyCredentials' } else { 'passwordCredentials' }
    $issues = [System.Collections.Generic.List[string]]::new()
    $unreadable = [System.Collections.Generic.List[object]]::new()
    $notes = [System.Collections.Generic.List[string]]::new()
    $formatNotes = {
        if ($notes.Count) { "`n`n**Review:**`n`n- " + ($notes -join "`n- ") }
    }

    foreach ($type in $types) {
        $name = switch ($type) {
            'passwordAddition' { 'the block on password addition' }
            'passwordLifetime' { 'password lifetime' }
            'asymmetricKeyLifetime' { 'certificate lifetime' }
        }
        # Entra uses an exclusive upper bound (181 days enforces 180 days or less).
        if ($type -ne 'passwordAddition') { $limit = $MaxDays - 1 }
        $gaps = [System.Collections.Generic.List[string]]::new()
        $errors = [System.Collections.Generic.List[object]]::new()
        $check = {
            param($Scope, [ref]$Exemption, [switch]$Custom)
            $Exemption.Value = $null
            if ($null -eq $Scope) { throw "Missing policy data for $name." }
            $rules = @($Scope.$collection | Where-Object restrictionType -EQ $type)
            if (!$rules.Count) {
                if (!$Custom) { return 'is not configured' }
                return # A custom policy inherits the default for an omitted restriction.
            }
            $rule = $rules[0]
            if ($rules.Count -gt 1 -or $rule.state -notin 'enabled', 'disabled', 'audit') { throw "Invalid restriction for $name." }
            if ($rule.state -eq 'audit') { return 'is in report mode' }
            if ($rule.state -eq 'disabled') { return 'is disabled' }
            $actors = @($rule.excludeActors.customSecurityAttributes | Where-Object { $_ } | ForEach-Object {
                Get-MtSafeMarkdown "$($_.id) $($_.operator) $($_.value)"
            })
            if ($actors.Count) {
                $Exemption.Value = "$name exempts callers with the custom security attribute $($actors -join ', ')."
            }
            $date = $rule.restrictForAppsCreatedAfterDateTime
            if ($null -ne $date -and "$date" -ne '/Date(-62135596800000)/') {
                # A local offset can move the minimum date outside the valid DateTimeOffset range.
                $year = if ($date -is [datetimeoffset]) { $date.Year } else { ([datetime]$date).Year }
                if ($year -gt 1) { return 'does not cover all creation dates' }
            }
            if ($type -ne 'passwordAddition') {
                $days = [Xml.XmlConvert]::ToTimeSpan($rule.maxLifetime).TotalDays
                if ($days -le 0) { throw "Invalid $name." }
                if ($days -gt $MaxDays) { return "exceeds $limit days" }
            }
        }

        try {
            $note = $null
            $policy = Invoke-MtGraphRequest @graph -RelativeUri 'policies/defaultAppManagementPolicy'
            if ($policy.isEnabled -isnot [bool]) { throw 'Missing or invalid default policy state.' }
            if (!$policy.isEnabled) { $gaps.Add('The default app management policy is disabled.') }
            foreach ($scope in 'applicationRestrictions', 'servicePrincipalRestrictions') {
                try {
                    $gap = & $check $policy.$scope ([ref]$note)
                    $target = if ($scope -eq 'applicationRestrictions') { 'applications' } else { 'service principals' }
                    if ($gap) { $gaps.Add("For $target, $name $gap.") }
                    if ($policy.isEnabled -and $note) { $notes.Add("For $target, $note") }
                } catch { $errors.Add($_) }
            }
            if (!$gaps.Count) {
                $policies = Invoke-MtGraphRequest @graph -RelativeUri 'policies/appManagementPolicies'
                foreach ($custom in $policies) {
                    $noteOnly = $false
                    try {
                        if ($custom.isEnabled -isnot [bool]) { throw 'Missing or invalid custom policy state.' }
                        if (!$custom.isEnabled) { continue }
                        $gap = & $check $custom.restrictions ([ref]$note) -Custom
                        if (!$gap -and !$note) { continue }
                        $noteOnly = !$gap
                        $policyName = Get-MtSafeMarkdown $custom.displayName
                        if (!$custom.id) { throw "Missing custom policy ID for $name." }
                        $id = [guid]$custom.id
                        $targets = @(Invoke-MtGraphRequest -ApiVersion beta -RelativeUri "policies/appManagementPolicies/$id/appliesTo?`$select=id" -ErrorAction Stop)
                        if ($targets.Count) {
                            if (!($targets | Where-Object id)) { throw "Missing assignment ID for $name." }
                            if ($gap) { $gaps.Add("In $policyName, $name $gap ($($targets.Count) assigned).") }
                            if ($note) { $notes.Add("In $policyName, $note") }
                        }
                    } catch {
                        # A read needed only to report a caller exemption must not change the result.
                        if ($noteOnly) { $notes.Add("Maester could not verify whether $policyName is assigned.") }
                        else { $errors.Add($_) }
                    }
                }
            }
        } catch { $errors.Add($_) }

        if ($gaps.Count) {
            $issues.AddRange($gaps)
            if ($errors.Count) { $issues.Add("Some settings for $name could not be verified.") }
        } elseif ($errors.Count) {
            $unreadable.AddRange($errors)
        } else {
            $setting = if ($type -eq 'passwordAddition') { 'block password addition' } else { "limit $name to $limit days or less" }
            $message = "Well done. The effective policies $setting for applications and service principals."
            if ($unreadable.Count) { $message += ' The separate check for a block on password addition was incomplete.' }
            Add-MtTestResultDetail -Result ($message + (& $formatNotes))
            return $true
        }
    }

    # For password lifetime either a complete block or a valid limit is sufficient.
    if ($unreadable.Count) {
        foreach ($failure in $unreadable) {
            if ($failure.Exception.Response.StatusCode -notin 401, 403 -and $failure.Exception.StatusCode -notin 401, 403) { throw $failure }
        }
        Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result 'Microsoft Graph denied access to app management policies or their assignments.'
        return $null
    }
    Add-MtTestResultDetail -Result ("Review these credential restrictions.`n`n- " + ($issues -join "`n- ") + (& $formatNotes))
    return $false
}
