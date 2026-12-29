function Test-MtAdsecNewPrivilegedAccount {
    <#
    .SYNOPSIS
    Lists Tier 0 accounts created within the change window.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9003',
        Title        = 'Privileged accounts created recently should be expected',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Info',
        Mitre        = ('T1136.002'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'ChangeDetection')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $window = Get-AdsecChangeWindow
    $rows = foreach ($account in Get-AdsecTier0Account -Attributes 'whenCreated') {
        $created = ConvertFrom-AdsecGeneralizedTime -Value $account.whenCreated
        if ($null -eq $created -or $created -lt $window.Since) { continue }
        New-AdsecAccountRow -Entry $account -NoDistinguishedName -Column ([ordered]@{ 'Tier 0 through' = $account.Via; Created = Format-AdsecDate -Date $created })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9003' -Rows $rows `
        -PassSummary "Well done. No Tier 0 account was created in the last $($window.Days) days." `
        -FailSummary "{0} Tier 0 account(s) were created in the last $($window.Days) days. Confirm each was expected.")
}
