function Test-MtAdsecPrivilegedCachedOnRodc {
    <#
    .SYNOPSIS
    Lists Tier 0 accounts whose password is stored on a read-only domain controller.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3016',
        Title        = 'Privileged account passwords should not be cached on read-only domain controllers',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'privileged-access',
        ResourceType = 'DomainController',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1003.003'),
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

    $rodcs = @(Get-AdsecDomainController | Where-Object IsReadOnly)
    if ($rodcs.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.3016' -Rows @() -PassSummary 'The domain has no read-only domain controllers.' -FailSummary 'Not applicable.')
    }
    $tier0 = @{}
    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read.') }
    foreach ($member in $privileged.Members) { if ($member.DistinguishedName) { $tier0[[string]$member.DistinguishedName] = $member } }
    foreach ($account in Get-AdsecTier0Account) { if (-not $tier0.ContainsKey([string]$account.DistinguishedName)) { $tier0[[string]$account.DistinguishedName] = $account } }
    $unread = @()
    $rows = foreach ($rodc in $rodcs) {
        $entry = Get-AdsecObjectByDn -DistinguishedName $rodc.DistinguishedName -Attributes 'msDS-RevealedList'
        if ($null -eq $entry) { $unread += $rodc.ShortName; continue }
        foreach ($value in @($entry.'msDS-RevealedList' | Where-Object { $_ })) {
            $dn = Get-AdsecDnBinaryDn -Value $value
            $match = $tier0.Keys | Where-Object { $_ -ieq $dn } | Select-Object -First 1
            if (-not $match) { continue }
            [pscustomobject]@{ _Ids = Get-AdsecEntryId -Entry $tier0[$match]; Account = Get-AdsecDnLabel -DistinguishedName $dn; 'Read-only domain controller' = $rodc.ShortName }
        }
    }
    if ($unread.Count -gt 0) {
        return (Complete-AdsecInvestigate -Reason ("The cached-password list of $($unread.Count) read-only domain controller(s) could not be read: " + ($unread -join ', ') + '.'))
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3016' -Rows $rows `
        -PassSummary 'Well done. No Tier 0 account password is cached on a read-only domain controller.' `
        -FailSummary '{0} Tier 0 account password(s) are cached on read-only domain controllers, so taking over that RODC gives them away.')
}
