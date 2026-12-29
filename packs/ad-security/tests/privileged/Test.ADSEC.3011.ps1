function Test-MtAdsecPrivilegedAccountCount {
    <#
    .SYNOPSIS
    Checks that the number of enabled Tier 0 user accounts is at most ADSEC.MaxPrivilegedAccounts.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3011',
        Title        = 'The number of privileged accounts should be kept small',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1078.002'),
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

    $max = Get-AdsecSettingNumber -Name 'ADSEC.MaxPrivilegedAccounts' -Default 50
    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read.') }
    $accounts = @($privileged.Members | Where-Object { $_.Enabled -and $_.ObjectClass -in 'user', 'inetOrgPerson' })
    $rows = if ($accounts.Count -gt $max) {
        $byGroup = @{}
        foreach ($account in $accounts) { foreach ($group in $account.Via) { $byGroup[$group] = 1 + [int]$byGroup[$group] } }
        foreach ($group in $byGroup.Keys) { [pscustomobject]@{ Group = $group; 'Enabled user accounts' = $byGroup[$group] } }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3011' -Rows $rows `
        -PassSummary "Well done. The domain has $($accounts.Count) enabled Tier 0 user account(s), within the limit of $max." `
        -FailSummary "The domain has $($accounts.Count) enabled Tier 0 user accounts, more than the limit of $max. The table shows how many are in each group (an account can be in several).")
}
