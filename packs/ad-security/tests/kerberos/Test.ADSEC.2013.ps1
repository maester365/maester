function Test-MtAdsecUserServicePrincipalName {
    <#
    .SYNOPSIS
    Lists enabled user accounts with a service principal name, whose Kerberos service tickets anyone can request and try to crack.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2013',
        Title        = 'User accounts with service principal names should be reviewed',
        Product      = 'ad',
        Feature      = 'service-principal-names',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1558.003'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Kerberos')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $filter = '(&(objectCategory=person)(objectClass=user)(servicePrincipalName=*)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $found = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'servicePrincipalName', 'pwdLastSet', 'msDS-SupportedEncryptionTypes', 'objectSid')
    $privileged = if ($found.Count -gt 0) { Get-AdsecPrivilegedPrincipal }
    $tier0 = 0
    $rows = foreach ($account in $found) {
        $sid = (ConvertTo-AdsecSid -Value $account.objectSid).Value
        $isTier0 = $privileged -and $sid -and (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged)
        if ($isTier0) { $tier0++ }
        $types = if ($account.'msDS-SupportedEncryptionTypes') { (ConvertFrom-AdsecEncryptionType -Value $account.'msDS-SupportedEncryptionTypes') -join ', ' } else { 'Not set (RC4 by default)' }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                'Tier 0'                    = if ($isTier0) { 'Yes' } else { 'No' }
                'Service principal names'   = Format-AdsecList -Value @($account.servicePrincipalName) -Max 3
                'Password last set'         = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.pwdLastSet)
                'Encryption types'          = $types
            })
    }
    $note = if ($tier0 -gt 0) { "$tier0 of them are Tier 0 (privileged) accounts: fix those first." }
    return (Complete-AdsecCheck -TestId 'ADSEC.2013' -Rows $rows -Note $note `
        -PassSummary 'Well done. No enabled user account has a service principal name.' `
        -FailSummary '{0} enabled user account(s) have a service principal name. Any domain user can request their service tickets and try to crack their passwords offline.')
}
