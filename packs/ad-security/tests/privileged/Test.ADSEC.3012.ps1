function Test-MtAdsecDnsAdminsMembers {
    <#
    .SYNOPSIS
    Lists members of DnsAdmins that are not Tier 0.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3012',
        Title        = 'DnsAdmins should have no members outside Tier 0',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1574'),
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

    $group = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(&(objectCategory=group)(sAMAccountName=DnsAdmins))' -Attributes 'objectSid' | Select-Object -First 1
    if ($null -eq $group) {
        return (Complete-AdsecCheck -TestId 'ADSEC.3012' -Rows @() -PassSummary 'The domain has no DnsAdmins group (Active Directory-integrated DNS is not installed).' -FailSummary 'Not applicable.')
    }
    $privileged = Get-AdsecPrivilegedPrincipal
    $rows = foreach ($member in Get-AdsecGroupMember -GroupDistinguishedName $group.DistinguishedName -Recurse) {
        if ($member.Sid -and $privileged -and (Test-AdsecPrivilegedSid -Sid $member.Sid -Privileged $privileged -AsTrustee)) { continue }
        New-AdsecAccountRow -Entry $member -Label 'Member' -Column ([ordered]@{ Type = Get-AdsecObjectClass -Entry $member; Enabled = if (Test-AdsecUacFlag -Entry $member -Flag 0x2) { 'No' } else { 'Yes' } })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3012' -Rows $rows `
        -PassSummary 'Well done. DnsAdmins has no members outside Tier 0.' `
        -FailSummary 'DnsAdmins has {0} member(s) that are not Tier 0.')
}
