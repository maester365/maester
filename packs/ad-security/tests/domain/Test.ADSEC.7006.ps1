function Test-MtAdsecOperatorGroupsUnprotected {
    <#
    .SYNOPSIS
    Checks that dSHeuristics does not exclude operator groups from AdminSDHolder protection (character 16).
    #>
    [MaesterTest(
        Id           = 'ADSEC.7006',
        Title        = 'Operator groups should stay protected by AdminSDHolder',
        Product      = 'ad',
        Feature      = 'directory-configuration',
        Area         = 'privileged-access',
        ResourceType = 'Tenant',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1098'),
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

    $value = Get-AdsecDsHeuristic
    if ($null -eq $value) { return (Complete-AdsecInvestigate -Reason 'The dSHeuristics value could not be read.') }
    $char = Get-AdsecDsHeuristicChar -Value $value -Position 16
    $mask = 0
    $rows = if ($char -and [int]::TryParse($char, [System.Globalization.NumberStyles]::HexNumber, $null, [ref]$mask) -and $mask -gt 0) {
        $groups = @(
            if ($mask -band 1) { 'Account Operators' }
            if ($mask -band 2) { 'Server Operators' }
            if ($mask -band 4) { 'Print Operators' }
            if ($mask -band 8) { 'Backup Operators' }
        )
        [pscustomobject]@{ Setting = 'dSHeuristics'; Value = $value; 'Groups excluded' = $groups -join ', ' }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.7006' -Rows $rows `
        -PassSummary 'Well done. All operator groups are protected by AdminSDHolder.' `
        -FailSummary 'Some operator groups are excluded from AdminSDHolder protection.')
}
