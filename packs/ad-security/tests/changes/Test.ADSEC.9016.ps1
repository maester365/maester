function Test-MtAdsecReplicationConflict {
    <#
    .SYNOPSIS
    Lists objects renamed by replication conflicts (CNF) and accounts renamed to $DUPLICATE- in the domain and configuration partitions.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9016',
        Title        = 'There should be no replication conflict objects',
        Product      = 'ad',
        Feature      = 'replication',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Changes')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $filter = '(|(cn=*\0ACNF:*)(sAMAccountName=$DUPLICATE-*))'
    try {
        $entries = @(foreach ($base in $context.DefaultNamingContext, $context.ConfigurationNamingContext) {
                Invoke-AdsecLdapSearch -BaseDN $base -Filter $filter -Attributes 'sAMAccountName', 'objectClass', 'whenCreated'
            })
    } catch {
        return (Complete-AdsecInvestigate -Reason "The directory could not be searched for conflict objects: $($_.Exception.Message)")
    }
    $rows = foreach ($entry in $entries) {
        [pscustomobject]@{
            _Ids    = @($entry.DistinguishedName, [string]$entry.sAMAccountName)
            Object  = ([string]$entry.DistinguishedName) -replace '\n|\\0A', ' '
            Type    = Get-AdsecObjectClass -Entry $entry
            Kind    = if ([string]$entry.sAMAccountName -like '$DUPLICATE-*') { 'Duplicate account name' } else { 'Name conflict (CNF)' }
            Created = Format-AdsecDate -Date (ConvertFrom-AdsecGeneralizedTime -Value $entry.whenCreated) -Empty ''
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9016' -Rows $rows `
        -PassSummary 'Well done. There are no replication conflict objects.' `
        -FailSummary '{0} replication conflict object(s) found.')
}
