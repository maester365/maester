function Test-MtAdsecTier0SmartCardRequired {
    <#
    .SYNOPSIS
    Lists enabled Tier 0 user accounts, other than the built-in Administrator, without "Smart card is required for interactive logon", so they still sign in with a password.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3026',
        Title        = 'Privileged user accounts should require a smart card for interactive sign-in',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'High',
        Mitre        = ('T1078.002', 'T1110'),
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

    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'pwdLastSet', 'lastLogonTimestamp') {
        if ((Get-AdsecObjectClass -Entry $account) -notin 'user', 'inetOrgPerson' -or (Test-AdsecUacFlag -Entry $account -Flag 0x2)) { continue }
        # The built-in Administrator (500) is the one permitted exception: it is often the break-glass account. krbtgt (502) is disabled.
        if ($account.Sid -match '-50[02]$') { continue }
        # userAccountControl 0x40000 (262144) is SMARTCARD_REQUIRED.
        if (Test-AdsecUacFlag -Entry $account -Flag 0x40000) { continue }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{
                'Tier 0 through'    = $account.Via
                'Password last set' = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.pwdLastSet)
                'Last sign-in'      = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.lastLogonTimestamp)
            })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3026' -Rows $rows `
        -PassSummary 'Well done. Every enabled Tier 0 user account, other than the built-in Administrator, requires a smart card for interactive sign-in.' `
        -FailSummary '{0} enabled Tier 0 user account(s) do not require a smart card for interactive sign-in, so they still sign in with a password.')
}
