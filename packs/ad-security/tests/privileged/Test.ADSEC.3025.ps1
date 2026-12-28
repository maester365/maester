function Test-MtAdsecTier0ServicePrincipalName {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts with a service principal name, whose password anyone in the domain can try to crack offline.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3025',
        Title        = 'Privileged user accounts should not have a service principal name',
        Product      = 'ad',
        Feature      = 'service-principal-names',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1558.003'),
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

    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'servicePrincipalName', 'pwdLastSet', 'msDS-SupportedEncryptionTypes') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson' -or (Test-AdsecUacFlag -Entry $account -Flag 0x2)) { continue }
        if ($account.Sid -match '-502$' -or -not $account.servicePrincipalName) { continue }
        $types = $account.'msDS-SupportedEncryptionTypes'
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{
                'Tier 0 through'    = $account.Via
                SPNs                = Format-AdsecList -Value @($account.servicePrincipalName) -Max 3
                'Password last set' = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.pwdLastSet)
                'Encryption types'  = if ($null -eq $types -or [string]$types -eq '' -or [long]$types -eq 0) { 'Not set (RC4 tickets by default)' } else { (ConvertFrom-AdsecEncryptionType -Value $types) -join ', ' }
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3025' -Rows $rows `
        -PassSummary 'Well done. No enabled Tier 0 user account has a service principal name.' `
        -FailSummary '{0} enabled Tier 0 user account(s) have a service principal name, so any domain user can request a ticket encrypted with their password and try to crack it offline.')
}
