function Test-MtAdsecExchangeGroupMembers {
    <#
    .SYNOPSIS
    Lists user members of Exchange Windows Permissions, Exchange Trusted Subsystem and Organization Management that are not Tier 0.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3020',
        Title        = 'Exchange permission groups should contain only Exchange servers and Tier 0 administrators',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098', 'T1222.001'),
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

    $names = 'Exchange Windows Permissions', 'Exchange Trusted Subsystem', 'Organization Management'
    $filter = '(&(objectCategory=group)(|' + (($names | ForEach-Object { "(sAMAccountName=$_)" }) -join '') + '))'
    $groups = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'objectSid')
    if ($groups.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.3020' -Rows @() -PassSummary 'The domain has none of the Exchange permission groups (Exchange has not been installed in this domain).' -FailSummary 'Not applicable.')
    }
    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 members cannot be told apart from others.') }
    $rows = foreach ($group in $groups) {
        foreach ($member in Get-AdsecGroupMember -GroupDistinguishedName $group.DistinguishedName -Recurse) {
            # Exchange servers (computers) and the nested Exchange groups belong here; people are what this check is about.
            if ((Get-AdsecObjectClass -Entry $member) -notin 'user', 'inetOrgPerson') { continue }
            if ($member.Sid -and (Test-AdsecPrivilegedSid -Sid $member.Sid -Privileged $privileged -AsTrustee)) { continue }
            New-AdsecAccountRow -Entry $member -Label 'Member' -Column ([ordered]@{ Group = [string]$group.sAMAccountName; Enabled = if (Test-AdsecUacFlag -Entry $member -Flag 0x2) { 'No' } else { 'Yes' } })
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3020' -Rows $rows `
        -PassSummary 'Well done. The Exchange permission groups contain no user accounts outside Tier 0.' `
        -FailSummary '{0} membership(s) put user accounts outside Tier 0 into Exchange permission groups.')
}
