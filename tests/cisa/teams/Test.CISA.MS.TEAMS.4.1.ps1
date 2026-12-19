function Test-MtCisaTeamsChannelEmailDisabled {
    <#
    .SYNOPSIS
    Checks that Teams channel email integration is disabled.

    .DESCRIPTION
    Reuses the CIS test with -RequireDisabled: both suites read the same Global client configuration setting, but CISA
    accepts only email integration turned off, where CIS v8 also accepts channel email limited to approved domains.
    The setting may not be available in every Microsoft 365 environment.
    #>
    [MaesterTest(
        Id                 = 'CISA.MS.TEAMS.4.1',
        Title              = 'Microsoft Teams email integration SHALL be disabled.',
        Product            = 'teams',
        Feature            = 'messaging',
        Area               = 'external-access',
        ResourceType       = 'Tenant',
        Severity           = 'Medium',
        UserImpact         = 'Medium',
        ImplementationCost = 'Low',
        Mitre              = 'T1566',
        Control            = 'cisa-scuba:MS.TEAMS.4.1',
        Service            = 'Teams',
        Author             = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (Test-MtCisaTeamsIsUSGovernment) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This policy is not applicable to GCC, GCC High, or DoD environments.'
        return $null
    }

    return Test-MtCisTeamsEmailToChannelDisabled -RequireDisabled
}
