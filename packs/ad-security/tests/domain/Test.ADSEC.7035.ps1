function Test-MtAdsecRidPoolConsumption {
    <#
    .SYNOPSIS
    Checks how much of the global RID space is used, and whether the RID master has stopped issuing RID pools.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7035',
        Title        = 'The domain should have relative identifiers left to issue',
        Product      = 'ad',
        Feature      = 'domain-and-forest',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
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

    $dn = "CN=RID Manager`$,CN=System,$($context.DefaultNamingContext)"
    $manager = Get-AdsecObjectByDn -DistinguishedName $dn -Attributes 'rIDAvailablePool', 'msDS-RIDPoolAllocationEnabled'
    if ($null -eq $manager -or $null -eq $manager.rIDAvailablePool) { return (Complete-AdsecInvestigate -Reason "The RID pool (rIDAvailablePool on $dn) could not be read.") }
    # The high 32 bits hold the ceiling of the global RID space, the low 32 bits the next RID the RID master will hand out.
    $pool = [uint64][int64]$manager.rIDAvailablePool
    $ceiling = [double]($pool -shr 32)
    $next = [double]($pool -band [uint64]4294967295)
    if ($ceiling -le 0) { return (Complete-AdsecInvestigate -Reason "The RID pool value on $dn could not be interpreted.") }
    $remaining = [math]::Max(0, $ceiling - $next)
    $percent = 100 * $remaining / $ceiling
    $unlocked = $ceiling -gt 1073741823
    $text = '{0:N0} of {1:N0} RIDs left ({2:0.#}%)' -f $remaining, $ceiling, $percent
    $rows = @(
        if ($percent -lt 10) { [pscustomobject]@{ Setting = 'Global RID space'; Value = $text; Expected = '10% or more left' } }
        if ([string]$manager.'msDS-RIDPoolAllocationEnabled' -eq 'FALSE') { [pscustomobject]@{ Setting = 'RID pool allocation'; Value = 'Blocked (msDS-RIDPoolAllocationEnabled is FALSE)'; Expected = 'Not blocked' } }
    )
    $space = $text + $(if ($unlocked) { '; the 31st bit has been unlocked' } else { '' })
    # The pass summary already gives the figures; a failure for blocked allocation alone needs them in a note.
    $note = if ($rows) { "Global RID space: $space." } else { '' }
    return (Complete-AdsecCheck -TestId 'ADSEC.7035' -Rows $rows -Note $note -NoSort `
        -PassSummary "Well done. The domain has $space, and the RID master is issuing RID pools." `
        -FailSummary 'The domain is running out of relative identifiers (RIDs): {0} problem(s) found.')
}
