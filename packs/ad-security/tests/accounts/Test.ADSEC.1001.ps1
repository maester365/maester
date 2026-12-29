function Test-MtAdsecPasswordNotRequired {
    <#
    .SYNOPSIS
    Checks that no enabled user account is allowed to have an empty password.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1001',
        Title        = 'Enabled user accounts should not be allowed an empty password',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1078.002', 'T1110'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Accounts')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Active Directory data could not be read.'
        return $null
    }

    # userAccountControl bit 0x20 (32) is PASSWD_NOTREQD; bit 0x2 is ACCOUNTDISABLE. Trust accounts (bit 0x800,
    # INTERDOMAIN_TRUST_ACCOUNT) carry PASSWD_NOTREQD by design and their password is set by the trust itself.
    $filter = '(&(objectCategory=person)(objectClass=user)(userAccountControl:1.2.840.113556.1.4.803:=32)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(!(userAccountControl:1.2.840.113556.1.4.803:=2048)))'
    $found = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter `
        -Attributes 'sAMAccountName', 'userAccountControl', 'pwdLastSet', 'whenCreated', 'objectSid'

    $exclusions = Get-AdsecExclusion -TestId 'ADSEC.1001'
    $rows = foreach ($account in $found) {
        $sid = if ($account.objectSid) { ([System.Security.Principal.SecurityIdentifier]::new([byte[]]$account.objectSid, 0)).Value }
        if (Test-AdsecExcluded -Exclusion $exclusions -Identifier $account.DistinguishedName, $sid, $account.sAMAccountName) { continue }
        $pwdLastSet = [long]$account.pwdLastSet
        [pscustomobject]@{
            Account             = $account.sAMAccountName
            'Password last set' = if ($pwdLastSet -gt 0) { [datetime]::FromFileTimeUtc($pwdLastSet).ToString('yyyy-MM-dd') } else { 'Never' }
            Flags               = (ConvertFrom-AdsecUserAccountControl -Value ([long]$account.userAccountControl)) -join ', '
            'Distinguished name' = $account.DistinguishedName
        }
    }
    $rows = @($rows | Sort-Object Account)

    $passed = $rows.Count -eq 0
    $summary = if ($passed) {
        'Well done. No enabled user account has the password-not-required flag.'
    } else {
        "$($rows.Count) enabled user account(s) have the password-not-required flag, so they may have an empty password."
    }
    Add-MtTestResultDetail -Result (Format-AdsecResult -Summary $summary -Rows $rows)
    return $passed
}
