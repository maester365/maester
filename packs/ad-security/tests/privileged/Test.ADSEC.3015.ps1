function Test-MtAdsecCertPublishersMembers {
    <#
    .SYNOPSIS
    Lists members of Cert Publishers that are not enterprise certification authority computers.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3015',
        Title        = 'Cert Publishers should contain only certification authority computers',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1649'),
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

    $group = Get-AdsecObjectByRid -Rid 517
    if ($null -eq $group) { return (Complete-AdsecInvestigate -Reason 'The Cert Publishers group (relative ID 517) could not be read.') }
    $caHosts = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $enrollment = "CN=Enrollment Services,CN=Public Key Services,CN=Services,$($context.ConfigurationNamingContext)"
    $cas = if (Get-AdsecObjectByDn -DistinguishedName $enrollment) { @(Invoke-AdsecLdapSearch -BaseDN $enrollment -Scope OneLevel -Filter '(objectClass=pKIEnrollmentService)' -Attributes 'dNSHostName') } else { @() }
    foreach ($ca in $cas) {
        if ($ca.dNSHostName) { [void]$caHosts.Add([string]$ca.dNSHostName) }
    }
    $rows = foreach ($member in Get-AdsecGroupMember -GroupDistinguishedName $group.DistinguishedName -Attributes 'dNSHostName') {
        $class = Get-AdsecObjectClass -Entry $member
        if ($class -eq 'computer' -and $member.dNSHostName -and $caHosts.Contains([string]$member.dNSHostName)) { continue }
        $label = if ($class -eq 'foreignSecurityPrincipal') { Resolve-AdsecSid -Sid $member.Sid } elseif ($member.sAMAccountName) { [string]$member.sAMAccountName } else { [string]$member.cn }
        [pscustomobject]@{ _Ids = Get-AdsecEntryId -Entry $member; Member = $label; Type = $class; 'Distinguished name' = $member.DistinguishedName }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3015' -Rows $rows `
        -PassSummary 'Well done. Cert Publishers contains only enterprise certification authority computers.' `
        -FailSummary 'Cert Publishers has {0} member(s) that are not enterprise certification authority computers of this forest.')
}
