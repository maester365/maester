function Test-MtCaHiddenTimeCondition {
    <#
    .SYNOPSIS
    Conditional Access policies should not have hidden time conditions.

    .DESCRIPTION
    Finds enabled Conditional Access policies and policy plan rules that have a time condition.
    The Microsoft Entra admin center doesn't show this condition.

    .EXAMPLE
    Invoke-MtTest -Id MT.1326

    .LINK
    https://maester.dev/docs/tests/MT.1326
    #>
    [MaesterTest(
        Id                 = 'MT.1326',
        Title              = 'Conditional Access policies should not have hidden time conditions.',
        Product            = 'entra',
        Feature            = 'conditional-access',
        Area               = 'access-control',
        ResourceType       = 'ConditionalAccessPolicy',
        Severity           = 'High',
        UserImpact         = 'Medium',
        ImplementationCost = 'Low',
        Mitre              = 'T1556.009',
        Service            = 'Graph',
        License            = 'AAD_PREMIUM',
        Author             = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        $policies = @(Get-MtConditionalAccessPolicy -ErrorAction Stop)
    } catch {
        if ($_.Exception.Response.StatusCode -notin 401, 403) { throw }
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $details = [System.Collections.Generic.List[string]]::new()
    foreach ($policy in $policies) {
        $times = $policy.conditions.times
        if ($policy.state -ne 'enabled' -or $null -eq $times) { continue }

        # A policy holds this condition as an object, and a plan rule as a dictionary.
        $windows = ($times | ConvertTo-Json -Depth 5 | ConvertFrom-Json).PSObject.Properties |
            Where-Object { $_.Name -ne 'includeAllTimes' -and $null -ne $_.Value }
        if ($times.includeAllTimes -and -not $windows) { continue }

        $limits = foreach ($window in $windows) {
            $verb = if ($window.Name -like 'exclude*') { "doesn't apply" } else { 'applies only' }
            $value = $window.Value
            if ($value.daysOfWeek) {
                $days = foreach ($day in $value.daysOfWeek) { [cultureinfo]::InvariantCulture.TextInfo.ToTitleCase($day) }
                $hours = if ($value.allDay) { 'all day' } else { "from $($value.startTime) to $($value.endTime)" -replace '(\d\d:\d\d):00', '$1' }
                "$verb on $($days -join ', '), $hours ($($value.timeZone))"
            } elseif ($value.startDateTime) {
                # Graph writes these dates the US way, such as "1/29/2027 6:00:00 PM".
                $start, $end = foreach ($date in $value.startDateTime, $value.endDateTime) {
                    [datetime]::Parse($date, [cultureinfo]::InvariantCulture).ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)
                }
                "$verb from $start to $end ($($value.timeZone))"
            } else {
                "$verb at times that Maester can't read"
            }
        }
        # Graph confirms the condition of a plan rule but leaves out its days and hours.
        if (-not $limits) { $limits = "has a time condition, but Microsoft Graph doesn't return its days or hours" }

        $name = Get-GraphObjectMarkdown -GraphObjects $policy -GraphObjectType ConditionalAccess -AsPlainTextLink
        $details.Add("$name $(Get-MtSafeMarkdown ($limits -join ' and ')).")
    }

    $failed = $details.Count -gt 0
    $unread = (Get-MtSession).CaPlanReadWarning
    if ($unread) { $details.Add('Maester could not read Conditional Access policy plans. Review their rules separately.') }
    $list = if ($details.Count) { "`n`n- " + ($details -join "`n- ") }

    if ($failed) {
        Add-MtTestResultDetail -Result ("Some Conditional Access policies have a time condition that the Microsoft Entra admin center doesn't show. The other Conditional Access checks don't take these hours into account. Find out who set them and why." + $list)
        return $false
    }
    if ($unread) {
        Add-MtTestResultDetail -Result ("Maester couldn't check every Conditional Access policy for hidden time conditions." + $list) -Investigate
        return $null
    }
    Add-MtTestResultDetail -Result 'Well done. No enabled Conditional Access policy is limited to certain times.'
    return $true
}
