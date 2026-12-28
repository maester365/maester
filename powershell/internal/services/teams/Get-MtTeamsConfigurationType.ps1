function Get-MtTeamsConfigurationType {
    <#
    .SYNOPSIS
    Names the Teams configuration type that a MicrosoftTeams Get-Cs cmdlet reads, or returns $null when
    Maester does not know a REST form for it.

    .DESCRIPTION
    Each type is read with GET {host}/Skype.Policy/configurations/{type}, the configuration API the
    MicrosoftTeams module calls. Every type listed here was compared with the module's output on a test
    tenant: same policies, same values. The configuration API also returns a few properties the module leaves out
    (ConfigId, ConfigMetadata, Key, and settings the module version does not know yet). For each type the name is
    the cmdlet's noun without Cs, except TenantFederationSettings.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $Command
    )

    $types = @{
        'Get-CsApplicationAccessPolicy'                   = 'ApplicationAccessPolicy'
        'Get-CsApplicationMeetingConfiguration'           = 'ApplicationMeetingConfiguration'
        'Get-CsExternalAccessPolicy'                      = 'ExternalAccessPolicy'
        'Get-CsInboundBlockedNumberPattern'               = 'InboundBlockedNumberPattern'
        'Get-CsInboundExemptNumberPattern'                = 'InboundExemptNumberPattern'
        'Get-CsOnlineAudioConferencingRoutingPolicy'      = 'OnlineAudioConferencingRoutingPolicy'
        'Get-CsOnlineDialInConferencingTenantSettings'    = 'OnlineDialInConferencingTenantSettings'
        'Get-CsOnlinePSTNGateway'                         = 'OnlinePSTNGateway'
        'Get-CsOnlineVoiceRoute'                          = 'OnlineVoiceRoute'
        'Get-CsOnlineVoiceRoutingPolicy'                  = 'OnlineVoiceRoutingPolicy'
        'Get-CsOnlineVoicemailPolicy'                     = 'OnlineVoicemailPolicy'
        'Get-CsTeamsAIPolicy'                             = 'TeamsAIPolicy'
        'Get-CsTeamsAcsFederationConfiguration'           = 'TeamsAcsFederationConfiguration'
        'Get-CsTeamsAppPermissionPolicy'                  = 'TeamsAppPermissionPolicy'
        'Get-CsTeamsAppSetupPolicy'                       = 'TeamsAppSetupPolicy'
        'Get-CsTeamsAudioConferencingPolicy'              = 'TeamsAudioConferencingPolicy'
        'Get-CsTeamsCallHoldPolicy'                       = 'TeamsCallHoldPolicy'
        'Get-CsTeamsCallParkPolicy'                       = 'TeamsCallParkPolicy'
        'Get-CsTeamsCallingPolicy'                        = 'TeamsCallingPolicy'
        'Get-CsTeamsChannelsPolicy'                       = 'TeamsChannelsPolicy'
        'Get-CsTeamsClientConfiguration'                  = 'TeamsClientConfiguration'
        'Get-CsTeamsComplianceRecordingPolicy'            = 'TeamsComplianceRecordingPolicy'
        'Get-CsTeamsCortanaPolicy'                        = 'TeamsCortanaPolicy'
        'Get-CsTeamsEducationAssignmentsAppPolicy'        = 'TeamsEducationAssignmentsAppPolicy'
        'Get-CsTeamsEducationConfiguration'               = 'TeamsEducationConfiguration'
        'Get-CsTeamsEmergencyCallRoutingPolicy'           = 'TeamsEmergencyCallRoutingPolicy'
        'Get-CsTeamsEmergencyCallingPolicy'               = 'TeamsEmergencyCallingPolicy'
        'Get-CsTeamsEnhancedEncryptionPolicy'             = 'TeamsEnhancedEncryptionPolicy'
        'Get-CsTeamsEventsPolicy'                         = 'TeamsEventsPolicy'
        'Get-CsTeamsExternalAccessConfiguration'          = 'TeamsExternalAccessConfiguration'
        'Get-CsTeamsFeedbackPolicy'                       = 'TeamsFeedbackPolicy'
        'Get-CsTeamsFilesPolicy'                          = 'TeamsFilesPolicy'
        'Get-CsTeamsGuestCallingConfiguration'            = 'TeamsGuestCallingConfiguration'
        'Get-CsTeamsGuestMeetingConfiguration'            = 'TeamsGuestMeetingConfiguration'
        'Get-CsTeamsGuestMessagingConfiguration'          = 'TeamsGuestMessagingConfiguration'
        'Get-CsTeamsIPPhonePolicy'                        = 'TeamsIPPhonePolicy'
        'Get-CsTeamsMediaConnectivityPolicy'              = 'TeamsMediaConnectivityPolicy'
        'Get-CsTeamsMeetingBroadcastConfiguration'        = 'TeamsMeetingBroadcastConfiguration'
        'Get-CsTeamsMeetingBroadcastPolicy'               = 'TeamsMeetingBroadcastPolicy'
        'Get-CsTeamsMeetingConfiguration'                 = 'TeamsMeetingConfiguration'
        'Get-CsTeamsMeetingPolicy'                        = 'TeamsMeetingPolicy'
        'Get-CsTeamsMessagingConfiguration'               = 'TeamsMessagingConfiguration'
        'Get-CsTeamsMessagingPolicy'                      = 'TeamsMessagingPolicy'
        'Get-CsTeamsMobilityPolicy'                       = 'TeamsMobilityPolicy'
        'Get-CsTeamsMultiTenantOrganizationConfiguration' = 'TeamsMultiTenantOrganizationConfiguration'
        'Get-CsTeamsNetworkRoamingPolicy'                 = 'TeamsNetworkRoamingPolicy'
        'Get-CsTeamsNotificationAndFeedsPolicy'           = 'TeamsNotificationAndFeedsPolicy'
        'Get-CsTeamsRoomVideoTeleConferencingPolicy'      = 'TeamsRoomVideoTeleConferencingPolicy'
        'Get-CsTeamsShiftsPolicy'                         = 'TeamsShiftsPolicy'
        'Get-CsTeamsSipDevicesConfiguration'              = 'TeamsSipDevicesConfiguration'
        'Get-CsTeamsTargetingPolicy'                      = 'TeamsTargetingPolicy'
        'Get-CsTeamsTemplatePermissionPolicy'             = 'TeamsTemplatePermissionPolicy'
        'Get-CsTeamsTranslationRule'                      = 'TeamsTranslationRule'
        'Get-CsTeamsUnassignedNumberTreatment'            = 'TeamsUnassignedNumberTreatment'
        'Get-CsTeamsUpdateManagementPolicy'               = 'TeamsUpdateManagementPolicy'
        'Get-CsTeamsUpgradeConfiguration'                 = 'TeamsUpgradeConfiguration'
        'Get-CsTeamsUpgradePolicy'                        = 'TeamsUpgradePolicy'
        'Get-CsTeamsVdiPolicy'                            = 'TeamsVdiPolicy'
        'Get-CsTeamsVirtualAppointmentsPolicy'            = 'TeamsVirtualAppointmentsPolicy'
        'Get-CsTeamsVoiceApplicationsPolicy'              = 'TeamsVoiceApplicationsPolicy'
        'Get-CsTeamsWorkLoadPolicy'                       = 'TeamsWorkLoadPolicy'
        'Get-CsTeamsWorkLocationDetectionPolicy'          = 'TeamsWorkLocationDetectionPolicy'
        'Get-CsTenantBlockedCallingNumbers'               = 'TenantBlockedCallingNumbers'
        'Get-CsTenantDialPlan'                            = 'TenantDialPlan'
        'Get-CsTenantFederationConfiguration'             = 'TenantFederationSettings'
        'Get-CsTenantNetworkRegion'                       = 'TenantNetworkRegion'
        'Get-CsTenantNetworkSite'                         = 'TenantNetworkSite'
        'Get-CsTenantNetworkSubnet'                       = 'TenantNetworkSubnet'
        'Get-CsTenantTrustedIPAddress'                    = 'TenantTrustedIPAddress'
        'Get-CsVideoInteropServiceProvider'               = 'VideoInteropServiceProvider'
    }
    return $types[$Command]
}
