function Test-MtAdsecKeyAdminsFullControl {
    <#
    .SYNOPSIS
    Checks that Key Admins and Enterprise Key Admins are not granted full control on the domain root.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4005',
        Title        = 'Key Admins and Enterprise Key Admins should not have full control of the domain',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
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

    $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $context.DefaultNamingContext } catch { $null }
    if ($null -eq $descriptor -or $descriptor.Aces.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'The permissions of the domain object could not be read.') }
    $keyAdmins = @(
        if ($context.DomainSid) { "$($context.DomainSid.Value)-526" }
        if ($context.RootDomainSid) { "$($context.RootDomainSid.Value)-527" }
    )
    $rows = foreach ($ace in $descriptor.Aces) {
        $sid = $ace.Sid.ToString()
        if ($sid -notin $keyAdmins) { continue }
        if ((Get-AdsecControlRight -Ace $ace -Property @() -ExtendedRight @() -IncludeInheritOnly) -notcontains 'GenericAll') { continue }
        [pscustomobject]@{ _Ids = @($sid); Principal = Get-AdsecPrincipalLabel -Sid $sid; SID = $sid; Rights = 'GenericAll'; Inherited = if ($ace.IsInherited) { 'Yes' } else { 'No' } }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.4005' -Rows $rows `
        -PassSummary 'Well done. Key Admins and Enterprise Key Admins do not have full control of the domain.' `
        -FailSummary '{0} entry(ies) give Key Admins or Enterprise Key Admins full control of the domain instead of the key credential right only.')
}
