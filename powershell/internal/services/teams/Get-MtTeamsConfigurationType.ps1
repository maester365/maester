function Get-MtTeamsConfigurationType {
    <#
    .SYNOPSIS
    Names the Teams configuration type that a MicrosoftTeams Get-Cs cmdlet reads, or returns $null when
    Maester does not know a REST form for it.

    .DESCRIPTION
    Each type is read with GET {host}/Skype.Policy/configurations/{type}, the configuration API the
    MicrosoftTeams module calls. Every type listed here was compared with the module's output on a test
    tenant: same policies, same values.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $Command
    )

    $types = @{
        'Get-CsExternalAccessPolicy'          = 'ExternalAccessPolicy'
        'Get-CsTeamsAppPermissionPolicy'      = 'TeamsAppPermissionPolicy'
        'Get-CsTeamsClientConfiguration'      = 'TeamsClientConfiguration'
        'Get-CsTeamsMeetingBroadcastPolicy'   = 'TeamsMeetingBroadcastPolicy'
        'Get-CsTeamsMeetingPolicy'            = 'TeamsMeetingPolicy'
        'Get-CsTeamsMessagingPolicy'          = 'TeamsMessagingPolicy'
        'Get-CsTenantFederationConfiguration' = 'TenantFederationSettings'
    }
    return $types[$Command]
}
