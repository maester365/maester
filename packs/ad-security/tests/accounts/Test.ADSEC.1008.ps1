function Test-MtAdsecGuestEnabled {
    <#
    .SYNOPSIS
    Checks that the domain's built-in Guest account is disabled.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1008',
        Title        = 'The built-in Guest account should be disabled',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1078.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Accounts')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $guest = Get-AdsecObjectByRid -Rid 501 -Attributes 'userAccountControl', 'lastLogonTimestamp'
    if ($null -eq $guest) { return (Complete-AdsecInvestigate -Reason 'The built-in Guest account (relative ID 501) could not be read.') }
    $rows = if (-not (Test-AdsecUacFlag -Entry $guest -Flag 0x2)) {
        New-AdsecAccountRow -Entry $guest -Column ([ordered]@{ 'Last sign-in' = Format-AdsecDate (ConvertFrom-AdsecFileTime $guest.lastLogonTimestamp) })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1008' -Rows $rows `
        -PassSummary 'Well done. The built-in Guest account is disabled.' `
        -FailSummary 'The built-in Guest account is enabled.')
}
