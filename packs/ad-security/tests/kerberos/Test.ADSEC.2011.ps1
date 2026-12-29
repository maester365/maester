function Test-MtAdsecWeakCertificateMapping {
    <#
    .SYNOPSIS
    Lists accounts whose altSecurityIdentities holds a weak certificate mapping.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2011',
        Title        = 'Accounts should not use weak explicit certificate mappings',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1649'),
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

    $rows = foreach ($account in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(altSecurityIdentities=*)' -Attributes 'sAMAccountName', 'altSecurityIdentities', 'userAccountControl', 'objectSid') {
        $weak = @(@($account.altSecurityIdentities) | Where-Object {
                # Strong: issuer and serial number (<SR>), subject key identifier (<SKI>) or public key hash (<SHA1-PUKEY>).
                $_ -like 'X509:*' -and $_ -notmatch '<SR>|<SKI>|<SHA1-PUKEY>'
            } | ForEach-Object { if ($_ -match '^X509:(<[^>]+>)(?:.*?(<[^>]+>))?') { ($Matches[1..2] | Where-Object { $_ }) -join '' } })
        if ($weak.Count -eq 0) { continue }
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                'Weak mappings' = Format-AdsecList -Value @($weak | Select-Object -Unique)
                Enabled         = if (Test-AdsecUacFlag -Entry $account -Flag 0x2) { 'No' } else { 'Yes' }
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.2011' -Rows $rows `
        -PassSummary 'Well done. No account has a weak explicit certificate mapping.' `
        -FailSummary '{0} account(s) map certificates by issuer and subject, subject only or e-mail address, which another certificate can match.')
}
