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

    foreach ($type in $types) {
        $gaps = [System.Collections.Generic.List[string]]::new()
        $errors = [System.Collections.Generic.List[object]]::new()
        $check = {
            param($Scope, [switch]$Custom)
            if ($null -eq $Scope) { throw "Missing policy data for $type." }
            $rules = @($Scope.$collection | Where-Object restrictionType -EQ $type)
            if (!$rules.Count) {
                if (!$Custom) { return 'not configured' }
                return # A custom policy inherits the default for an omitted restriction.
            }
            $rule = $rules[0]
            if ($rules.Count -gt 1 -or $rule.state -notin 'enabled', 'disabled', 'audit') { throw "Invalid $type restriction." }
            if ($rule.state -ne 'enabled') { return $rule.state }
            $date = $rule.restrictForAppsCreatedAfterDateTime
            if ($null -ne $date -and "$date" -ne '/Date(-62135596800000)/' -and [datetimeoffset]$date -ne [datetimeoffset]::MinValue) {
                return 'does not cover all creation dates'
            }
            if ($type -ne 'passwordAddition') {
                $days = [Xml.XmlConvert]::ToTimeSpan($rule.maxLifetime).TotalDays
                if ($days -le 0) { throw "Invalid $type lifetime." }
                if ($days -gt $MaxDays) { return "maximum lifetime exceeds $MaxDays days" }
            }
        }

        try {
            $policy = Invoke-MtGraphRequest @graph -RelativeUri 'policies/defaultAppManagementPolicy'
            if ($policy.isEnabled -isnot [bool]) { throw 'Missing or invalid default policy state.' }
            if (!$policy.isEnabled) { $gaps.Add('The default app management policy is disabled.') }
            foreach ($scope in 'applicationRestrictions', 'servicePrincipalRestrictions') {
                try {
                    $gap = & $check $policy.$scope
                    if ($gap) { $gaps.Add("$scope ($type): $gap.") }
                } catch { $errors.Add($_) }
            }
            if (!$gaps.Count) {
                $policies = Invoke-MtGraphRequest @graph -RelativeUri 'policies/appManagementPolicies'
                foreach ($custom in $policies) {
                    try {
                        if ($custom.isEnabled -isnot [bool]) { throw 'Missing or invalid custom policy state.' }
                        if (!$custom.isEnabled) { continue }
                        $gap = & $check $custom.restrictions -Custom
                        if (!$gap) { continue }
                        if (!$custom.id) { throw "Missing custom policy ID for $type." }
                        $id = [guid]$custom.id
                        $targets = @(Invoke-MtGraphRequest -ApiVersion beta -RelativeUri "policies/appManagementPolicies/$id/appliesTo?`$select=id" -ErrorAction Stop)
                        if ($targets.Count) {
                            if (!($targets | Where-Object id)) { throw "Missing assignment ID for $type." }
                            $gaps.Add("$(Get-MtSafeMarkdown $custom.displayName) ($type): $gap for $($targets.Count) assigned objects.")
                        }
                    } catch { $errors.Add($_) }
                }
            }
        } catch { $errors.Add($_) }

        if ($gaps.Count) {
            $issues.AddRange($gaps)
            if ($errors.Count) { $issues.Add("Some $type settings could not be verified.") }
        } elseif ($errors.Count) {
            $unreadable.AddRange($errors)
        } else {
            $setting = if ($type -eq 'passwordAddition') { 'block password addition' } else { "enforce $type with a maximum of $MaxDays days" }
            $message = "Well done. The effective policies $setting for applications and service principals."
            if ($unreadable.Count) { $message += ' The separate check for a block on password addition was incomplete.' }
            Add-MtTestResultDetail -Result $message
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
    Add-MtTestResultDetail -Result ("Review these credential restrictions.`n`n- " + ($issues -join "`n- "))
    return $false
}
