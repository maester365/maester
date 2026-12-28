function Test-MtAdsecDnsAdminsControl {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that own the DnsAdmins group or can change its members or permissions.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4023',
        Title        = 'Only Tier 0 principals should control the DnsAdmins group',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098', 'T1574'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
        Tag          = ('ADSEC', 'Permissions')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $group = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(&(objectCategory=group)(sAMAccountName=DnsAdmins))' -Attributes 'objectSid', 'nTSecurityDescriptor' -SecurityDescriptor | Select-Object -First 1
    if ($null -eq $group) {
        return (Complete-AdsecCheck -TestId 'ADSEC.4023' -Rows @() -PassSummary 'The domain has no DnsAdmins group (Active Directory-integrated DNS is not installed).' -FailSummary 'Not applicable.')
    }
    if ($null -eq $group.nTSecurityDescriptor) { return (Complete-AdsecInvestigate -Reason "The permissions of $($group.DistinguishedName) could not be read.") }
    $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$group.nTSecurityDescriptor)
    $rows = foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -IncludeOwner) { New-AdsecPrincipalRow -Grant $grant -Id $group.DistinguishedName }
    return (Complete-AdsecCheck -TestId 'ADSEC.4023' -Rows $rows `
        -PassSummary 'Well done. Only Tier 0 principals can change the DnsAdmins group.' `
        -FailSummary '{0} principal(s) outside Tier 0 can add members to DnsAdmins or change its permissions, and so run code on the domain controllers that run DNS.')
}
