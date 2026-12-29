function Test-MtAdsecTier0OuGpoLink {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that can link Group Policy objects to, or block inheritance on, an OU that holds Tier 0 accounts, groups or computers.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4025',
        Title        = 'Only Tier 0 principals should be able to link GPOs to OUs that hold privileged objects',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1484.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
        Tag          = ('ADSEC', 'Permissions')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $dcOu = "OU=Domain Controllers,$($context.DefaultNamingContext)"
    # The OUs above each Tier 0 object: a GPO linked to any of them applies to it. The domain and the Domain
    # Controllers OU are left to ADSEC.6004.
    $ous = [ordered]@{}
    foreach ($object in Get-AdsecTier0Object -Privileged $privileged) {
        $parts = [regex]::Split([string]$object.DistinguishedName, '(?<!\\),')
        for ($i = 1; $i -lt $parts.Count; $i++) {
            if ($parts[$i] -notmatch '^OU=') { continue }
            $ou = $parts[$i..($parts.Count - 1)] -join ','
            if ($ou -eq $dcOu) { continue }
            if (-not $ous.Contains($ou)) { $ous[$ou] = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase) }
            [void]$ous[$ou].Add([string]$object.Name)
        }
    }
    if ($ous.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.4025' -Rows @() -PassSummary 'No Tier 0 object sits in an OU other than the Domain Controllers OU.' -FailSummary 'Not applicable.')
    }
    $rights = @{ Property = @('gPLink', 'gPOptions'); ExtendedRight = @() }
    $read = 0
    $rows = foreach ($ou in $ous.Keys) {
        $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $ou } catch { $null }
        if ($null -eq $descriptor -or $descriptor.Aces.Count -eq 0) { continue }
        $read++
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -IncludeOwner -RightParameters $rights) {
            $grant.Rights = @($grant.Rights | Where-Object { $_ -notlike 'ControlAccess*' -and $_ -notlike 'Self*' })
            if ($grant.Rights.Count -eq 0) { continue }
            New-AdsecPrincipalRow -Grant $grant -Id $ou -Before ([ordered]@{ OU = $ou; 'Tier 0 objects' = Format-AdsecList -Value @($ous[$ou]) -Max 3 })
        }
    }
    if ($read -eq 0) { return (Complete-AdsecInvestigate -Reason "The permissions of the $($ous.Count) OU(s) holding Tier 0 objects could not be read.") }
    $note = if ($read -lt $ous.Count) { "The permissions of $($ous.Count - $read) of the $($ous.Count) OU(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.4025' -Rows $rows -Note $note -NoSort `
        -PassSummary "Well done. Only Tier 0 principals can link GPOs to the $($ous.Count) OU(s) that hold Tier 0 objects." `
        -FailSummary '{0} permission(s) let principals outside Tier 0 link GPOs to OUs that hold Tier 0 objects, and so run code as those accounts or on those computers.')
}
