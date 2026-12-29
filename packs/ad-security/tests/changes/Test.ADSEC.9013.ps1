function Test-MtAdsecRecentObject {
    <#
    .SYNOPSIS
    Lists accounts, groups, OUs, GPOs, trusts and password policies created within the change window.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9013',
        Title        = 'Objects created recently should be expected',
        Product      = 'ad',
        Feature      = 'domain-and-forest',
        Area         = 'privileged-access',
        ResourceType = 'Tenant',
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
    $since = ConvertTo-AdsecGeneralizedTimeFilter -Date $window.Since
    $filter = "(&(whenCreated>=$since)(|(objectClass=user)(objectClass=group)(objectClass=organizationalUnit)(objectClass=groupPolicyContainer)(objectClass=trustedDomain)(objectClass=msDS-PasswordSettings)))"
    $found = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'name', 'displayName', 'objectClass', 'whenCreated', 'objectSid')
    $rows = foreach ($entry in $found | Sort-Object { ConvertFrom-AdsecGeneralizedTime -Value $_.whenCreated } -Descending) {
        $label = if ($entry.displayName -and (Get-AdsecObjectClass -Entry $entry) -eq 'groupPolicyContainer') { [string]$entry.displayName } else { $null }
        $row = New-AdsecAccountRow -Entry $entry -Label 'Object' -Column ([ordered]@{
                Type    = Get-AdsecObjectClass -Entry $entry
                Created = Format-AdsecDate -Date (ConvertFrom-AdsecGeneralizedTime -Value $entry.whenCreated)
            })
        if ($label) { $row.Object = $label; $row._Ids = @($row._Ids) + $label }
        $row
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9013' -Rows $rows -NoSort `
        -PassSummary "Well done. No account, group, OU, GPO, trust or password policy was created in the last $($window.Days) days." `
        -FailSummary "{0} account(s), group(s), OU(s), GPO(s), trust(s) or password policies were created in the last $($window.Days) days. Confirm each was expected.")
}
