function Test-MtAdsecDnsContainerPermissions {
    <#
    .SYNOPSIS
    Lists explicit control rights held outside Tier 0 on the MicrosoftDNS containers of the domain and the DNS application partitions.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4017',
        Title        = 'Only Tier 0 principals and DnsAdmins should control the MicrosoftDNS containers',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1222.001'),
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
    $dnsAdmins = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(&(objectCategory=group)(sAMAccountName=DnsAdmins))' -Attributes 'objectSid' | Select-Object -First 1
    # DnsAdmins holds these rights by default; its members are checked by ADSEC.3012.
    $expected = @(if ($dnsAdmins) { (ConvertTo-AdsecSid -Value $dnsAdmins.objectSid).Value })
    $targets = "CN=MicrosoftDNS,CN=System,$($context.DefaultNamingContext)", "CN=MicrosoftDNS,DC=DomainDnsZones,$($context.DefaultNamingContext)", "CN=MicrosoftDNS,DC=ForestDnsZones,$($context.RootDomainNamingContext)"
    $found = 0
    $unread = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($target in $targets) {
        if ($null -eq (Get-AdsecObjectByDn -DistinguishedName $target)) { continue }
        $found++
        $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $target } catch { $null }
        if ($null -eq $descriptor -or $descriptor.Aces.Count -eq 0) { $unread.Add($target); continue }
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -ExpectedSid $expected -IncludeOwner -ExplicitOnly) {
            New-AdsecPrincipalRow -Grant $grant -Before ([ordered]@{ Container = $target }) -Id @($target)
        }
    }
    if ($found -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.4017' -Rows @() -PassSummary 'No MicrosoftDNS container was found: DNS zones are not stored in Active Directory here, or the partitions are not on this domain controller.' -FailSummary 'Not applicable.')
    }
    if ($unread.Count -eq $found) { return (Complete-AdsecInvestigate -Reason 'The permissions of the MicrosoftDNS containers could not be read.') }
    $note = if ($unread.Count -gt 0) { "The permissions of these containers could not be read: $($unread -join '; ')." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4017' -Rows $rows -Note $note `
        -PassSummary 'Well done. Only Tier 0 principals and DnsAdmins control the MicrosoftDNS containers.' `
        -FailSummary '{0} explicit permission(s) outside Tier 0 give control of a MicrosoftDNS container.')
}
