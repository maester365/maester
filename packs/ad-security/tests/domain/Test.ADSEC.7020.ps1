function Test-MtAdsecLdapIpDenyList {
    <#
    .SYNOPSIS
    Lists LDAP query policies that block LDAP clients by IP address.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7020',
        Title        = 'LDAP IP deny lists should be reviewed',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Info',
        Mitre        = ('T1685'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:queryPolicy:ReadProperty'),
        Tag          = ('ADSEC', 'Domain')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $container = "CN=Query-Policies,CN=Directory Service,CN=Windows NT,CN=Services,$($context.ConfigurationNamingContext)"
    if ($null -eq (Get-AdsecObjectByDn -DistinguishedName $container -Attributes 'cn')) { return (Complete-AdsecInvestigate -Reason "The LDAP query policies ($container) could not be read.") }
    $rows = foreach ($policy in Invoke-AdsecLdapSearch -BaseDN $container -Scope OneLevel -Filter '(&(objectClass=queryPolicy)(lDAPIPDenyList=*))' -Attributes 'name', 'lDAPIPDenyList') {
        # One value comes back as a byte array, several as an array of them: don't let a single value unroll into bytes.
        $values = [System.Collections.Generic.List[byte[]]]::new()
        if ($policy.lDAPIPDenyList -is [byte[]]) { $values.Add($policy.lDAPIPDenyList) } else { foreach ($item in @($policy.lDAPIPDenyList)) { $values.Add([byte[]]$item) } }
        $entries = foreach ($value in $values) {
            $bytes = [byte[]]$value
            if ($bytes.Count -eq 8) { '{0} (mask {1})' -f ([ipaddress][byte[]]$bytes[0..3]), ([ipaddress][byte[]]$bytes[4..7]) }
            else { [System.BitConverter]::ToString($bytes) }
        }
        [pscustomobject]@{
            _Ids               = @([string]$policy.DistinguishedName, [string]$policy.name)
            'Query policy'     = [string]$policy.name
            'Denied addresses' = Format-AdsecList -Value @($entries) -Max 5
            Entries            = @($entries).Count
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.7020' -Rows $rows `
        -PassSummary 'Well done. No LDAP query policy blocks clients by IP address.' `
        -FailSummary '{0} LDAP query policy(ies) block LDAP clients by IP address. Confirm each entry is intended.')
}
