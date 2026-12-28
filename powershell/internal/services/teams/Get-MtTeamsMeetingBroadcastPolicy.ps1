function Get-MtTeamsMeetingBroadcastPolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param()

    $cacheKey = 'GlobalMeetingBroadcastPolicy'
    if (-not $__MtSession.TeamsCache.ContainsKey($cacheKey)) {
        $policies = @(Invoke-MtTeamsCommand -Command Get-CsTeamsMeetingBroadcastPolicy -Identity Global)
        if ($policies.Count -ne 1 -or $policies[0].Identity -ne 'Global') {
            throw 'Teams did not return exactly one Global meeting broadcast policy.'
        }
        $__MtSession.TeamsCache[$cacheKey] = $policies[0]
    }

    return $__MtSession.TeamsCache[$cacheKey]
}
