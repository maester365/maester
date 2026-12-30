function Test-MtCaHiddenTimeCondition {
    <#
    .SYNOPSIS
    Conditional Access policies should not have hidden time conditions.

    .DESCRIPTION
    Finds enabled Conditional Access policies and policy plan rules with a hidden schedule.
    The Microsoft Entra admin center doesn't show this condition.

    .EXAMPLE
    Invoke-MtTest -Id MT.9878

    .LINK
    https://maester.dev/docs/tests/MT.9878
    #>
    [MaesterTest(
        Id                 = 'MT.9878',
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
    $failed = $false
    $review = $false
    $kinds = 'includeDays', 'excludeDays', 'includeRange', 'excludeRange'
    $dateFormat = "yyyy-MM-dd'T'HH:mm:ss.FFFFFFFK"
    $weekdays = [enum]::GetNames([System.DayOfWeek])
    $clock = '^(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d{1,7})?)?$'
    foreach ($policy in $policies) {
        $times = $policy.conditions.times
        if ($policy.state -ne 'enabled' -or $null -eq $times) { continue }

        $fields = if ($times -is [System.Collections.IDictionary]) { $times.psbase.Keys } else { $times.PSObject.Properties.Name }
        $unreadable = $false
        foreach ($field in $fields) {
            if ($field -notin $kinds -and $field -ne 'includeAllTimes' -and $field -notlike '@odata.*' -and $null -ne $times.$field) {
                $unreadable = $true
            }
        }

        $limits = foreach ($kind in $kinds) {
            $window = $times.$kind
            if ($null -eq $window) { continue }
            $verb = if ($kind -like 'include*') { 'applies only' } else { "doesn't apply" }
            $zone = if ($window.timeZone) { " ($($window.timeZone))" }
            if ($kind -like '*Range') {
                # Graph dates can arrive as strings or as dates converted to the computer's time zone.
                $dates = foreach ($value in $window.startDateTime, $window.endDateTime) {
                    if ($null -eq $value) { continue }
                    $date = [datetime]::MinValue
                    if ($value -is [datetime]) {
                        $date = $value
                    } elseif ($value -is [datetimeoffset]) {
                        $date = $value.UtcDateTime
                    } elseif (-not [datetime]::TryParseExact($value, $dateFormat, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$date)) {
                        continue
                    }
                    if ($date.Kind -eq 'Local') { $date = $date.ToUniversalTime() }
                    $date.ToString($dateFormat, [cultureinfo]::InvariantCulture)
                }
                if (@($dates).Count -ne 2) {
                    $unreadable = $true
                    continue
                }
                "$verb from $($dates[0]) to $($dates[1])$zone"
            } else {
                $invalidDays = @($window.daysOfWeek | Where-Object { $_ -notin $weekdays })
                if (-not $window.daysOfWeek -or $invalidDays.Count -or $window.allDay -isnot [bool] -or
                    (-not $window.allDay -and ($window.startTime -notmatch $clock -or $window.endTime -notmatch $clock))) {
                    $unreadable = $true
                    continue
                }
                $days = foreach ($day in $window.daysOfWeek) { [cultureinfo]::InvariantCulture.TextInfo.ToTitleCase($day) }
                $hours = if ($window.allDay) { 'all day' } else { "from $($window.startTime) to $($window.endTime)" -replace '(\d\d:\d\d):00(?:\.0+)?(?= |$)', '$1' }
                "$verb on $($days -join ', '), $hours$zone"
            }
        }
        if (-not $limits -and -not $unreadable -and $times.includeAllTimes -is [bool] -and $times.includeAllTimes) { continue }

        $name = Get-GraphObjectMarkdown -GraphObjects $policy -GraphObjectType ConditionalAccess -AsPlainTextLink
        if ($limits) {
            $details.Add("$name $(Get-MtSafeMarkdown ($limits -join ' and ')).")
            $failed = $true
        }
        if ($unreadable -or -not $limits) {
            $details.Add("$name has a time condition that Maester can't read.")
            $review = $true
        }
    }

    if ((Get-MtSession).CaPlanReadWarning) {
        $details.Add('Maester could not read Conditional Access policy plans. Review their rules separately.')
        $review = $true
    }
    $list = if ($details.Count) { "`n`n- " + ($details -join "`n- ") }
    if ($failed) {
        Add-MtTestResultDetail -Result ("At least one enabled Conditional Access policy has a hidden schedule. Other checks can miss these hours. Find out who set them and why." + $list)
        return $false
    }
    if ($review) {
        Add-MtTestResultDetail -Result ("Maester couldn't check every Conditional Access policy for hidden time conditions." + $list) -Investigate
        return $null
    }
    Add-MtTestResultDetail -Result 'Well done. No enabled Conditional Access policy has a hidden schedule.'
    return $true
}
