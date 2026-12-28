function Test-MtAdsecForeignPrincipalInPrivilegedGroup {
    <#
    .SYNOPSIS
    Lists foreign security principals that are members of Tier 0 groups.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3010',
        Title        = 'Principals from other forests should not be members of privileged groups',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1199'),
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
    $rows = foreach ($member in $privileged.Members | Where-Object { $_.ObjectClass -eq 'foreignSecurityPrincipal' }) {
        New-AdsecAccountRow -Entry $member -Label 'SID' -Column ([ordered]@{ Name = Resolve-AdsecSid -Sid $member.Sid; 'Member of' = @($member.Via) -join ', ' }) -NoDistinguishedName
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3010' -Rows $rows `
        -PassSummary 'Well done. No principal from another forest or domain is a member of a privileged group.' `
        -FailSummary '{0} principal(s) from outside the domain are members of privileged groups.')
}
