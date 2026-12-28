function Test-MtAdsecDisabledPrivilegedMember {
    <#
    .SYNOPSIS
    Lists disabled accounts that are still members of Tier 0 groups.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3004',
        Title        = 'Disabled accounts should be removed from privileged groups',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Privileged')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read.') }
    $rows = foreach ($member in $privileged.Members) {
        if ($member.Enabled -or $member.ObjectClass -in 'group', 'foreignSecurityPrincipal' -or $member.Sid -like '*-502') { continue }
        New-AdsecAccountRow -Entry $member -Column ([ordered]@{ 'Member of' = @($member.Via) -join ', '; Type = $member.ObjectClass })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3004' -Rows $rows `
        -PassSummary 'Well done. No disabled account is a member of a privileged group.' `
        -FailSummary '{0} disabled account(s) are still members of privileged groups.')
}
