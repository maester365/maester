function Test-MtAdsecEntraKerberosKeyAge {
    <#
    .SYNOPSIS
    Checks that the krbtgt_AzureAD account, which holds the Microsoft Entra Kerberos server key, had its key rotated in the last 180 days.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9505',
        Title        = 'The Microsoft Entra Kerberos server key should be rotated regularly',
        Product      = 'ad',
        RelatedProduct = ('entra'),
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1558.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Hybrid')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    try {
        $account = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(&(objectCategory=person)(sAMAccountName=krbtgt_AzureAD))' -Attributes 'sAMAccountName', 'pwdLastSet', 'whenCreated', 'objectSid', 'userAccountControl')[0]
    } catch {
        return (Complete-AdsecInvestigate -Reason "The krbtgt_AzureAD account could not be searched for: $($_.Exception.Message)")
    }
    if ($null -eq $account) {
        return (Complete-AdsecCheck -TestId 'ADSEC.9505' -Rows @() -PassSummary 'This domain does not use Microsoft Entra Kerberos (no krbtgt_AzureAD account).' -FailSummary 'Not applicable.')
    }
    $set = ConvertFrom-AdsecFileTime $account.pwdLastSet
    $age = Get-AdsecAgeDays $set
    $rows = if ($null -eq $age -or $age -gt 180) { New-AdsecAccountRow -Entry $account -Column ([ordered]@{ 'Key last rotated' = Format-AdsecDate $set; 'Age (days)' = $age }) }
    return (Complete-AdsecCheck -TestId 'ADSEC.9505' -Rows $rows `
        -PassSummary "Well done. The Microsoft Entra Kerberos server key was rotated $age day(s) ago." `
        -FailSummary 'The Microsoft Entra Kerberos server key has not been rotated in the last 180 days.')
}
