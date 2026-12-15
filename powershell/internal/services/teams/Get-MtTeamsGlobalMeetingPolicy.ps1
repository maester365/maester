function Get-MtTeamsGlobalMeetingPolicy {
    [CmdletBinding()]
    param()

    $policies = Get-MtTeamsMeetingPolicy -GlobalOnly
    return $policies[0]
}
