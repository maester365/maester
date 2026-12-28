function Test-MtAdsecSysvolReplicationFrs {
    <#
    .SYNOPSIS
    Checks that SYSVOL replication has been migrated from FRS to DFS Replication.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7012',
        Title        = 'SYSVOL should be replicated by DFS Replication, not FRS',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Domain')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $system = "CN=System,$($context.DefaultNamingContext)"
    $global = Get-AdsecObjectByDn -DistinguishedName "CN=DFSR-GlobalSettings,$system" -Attributes 'msDFSR-Flags'
    $dfsrSysvol = Get-AdsecObjectByDn -DistinguishedName "CN=Domain System Volume,CN=DFSR-GlobalSettings,$system"
    $flags = if ($global -and $null -ne $global.'msDFSR-Flags' -and [string]$global.'msDFSR-Flags' -ne '') { [int]$global.'msDFSR-Flags' }
    $states = @{ 0 = 'Start'; 16 = 'Prepared'; 32 = 'Redirected'; 48 = 'Eliminated' }
    $rows = if ($flags -eq 48 -or ($null -eq $flags -and $dfsrSysvol)) { @() }
    elseif ($null -ne $flags) { [pscustomobject]@{ Replication = 'Migration from FRS to DFS Replication not finished'; State = if ($states.ContainsKey($flags)) { "$($states[$flags]) ($flags)" } else { $flags } } }
    else { [pscustomobject]@{ Replication = 'FRS (File Replication Service)'; State = 'No DFS Replication configuration for SYSVOL' } }
    return (Complete-AdsecCheck -TestId 'ADSEC.7012' -Rows $rows `
        -PassSummary 'Well done. SYSVOL is replicated by DFS Replication.' `
        -FailSummary 'SYSVOL is still replicated, fully or partly, by the deprecated File Replication Service.')
}
