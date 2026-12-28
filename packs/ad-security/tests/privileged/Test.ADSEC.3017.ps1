function Test-MtAdsecRodcPasswordPolicy {
    <#
    .SYNOPSIS
    Checks the Allowed and Denied password replication lists of every read-only domain controller.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3017',
        Title        = 'Read-only domain controller password replication policies should exclude privileged and broad groups',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'privileged-access',
        ResourceType = 'DomainController',
        Severity     = 'Medium',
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
        return (Complete-AdsecCheck -TestId 'ADSEC.3017' -Rows @() -PassSummary 'The domain has no read-only domain controllers.' -FailSummary 'Not applicable.')
    }
    $privileged = Get-AdsecPrivilegedPrincipal
    $domainSid = $context.DomainSid.Value
    $broad = @{ "$domainSid-513" = 'Domain Users'; "$domainSid-515" = 'Domain Computers'; 'S-1-5-11' = 'Authenticated Users'; 'S-1-1-0' = 'Everyone' }
    # The Denied list defaults ANSSI checks for.
    $neverReveal = [ordered]@{ 'S-1-5-32-544' = 'Administrators'; 'S-1-5-32-549' = 'Server Operators'; 'S-1-5-32-548' = 'Account Operators'; 'S-1-5-32-551' = 'Backup Operators'; "$domainSid-572" = 'Denied RODC Password Replication Group' }
    $sidOfDn = @{}
    $rows = foreach ($rodc in $rodcs) {
        $entry = Get-AdsecObjectByDn -DistinguishedName $rodc.DistinguishedName -Attributes 'msDS-RevealOnDemandGroup', 'msDS-NeverRevealGroup'
        if ($null -eq $entry) { continue }
        foreach ($list in 'msDS-RevealOnDemandGroup', 'msDS-NeverRevealGroup') {
            foreach ($dn in @($entry.$list | Where-Object { $_ })) {
                if (-not $sidOfDn.ContainsKey($dn)) {
                    $object = Get-AdsecObjectByDn -DistinguishedName $dn -Attributes 'objectSid'
                    $sidOfDn[$dn] = if ($object) { (ConvertTo-AdsecSid -Value $object.objectSid).Value }
                }
            }
        }
        foreach ($dn in @($entry.'msDS-RevealOnDemandGroup' | Where-Object { $_ })) {
            $sid = $sidOfDn[$dn]
            $problem = if ($sid -and $broad.ContainsKey($sid)) { "The Allowed list includes $($broad[$sid]), so almost any account can be cached." }
            elseif ($sid -and $privileged -and (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged)) { "The Allowed list includes Tier 0 principal $(Get-AdsecDnLabel -DistinguishedName $dn)." }
            # ANSSI: no built-in principal (RID below 1000) other than Allowed RODC Password Replication Group.
            elseif ($sid -and $sid -ne "$domainSid-571" -and $sid -match '-(\d+)$' -and [long]$Matches[1] -lt 1000) { "The Allowed list includes built-in principal $(Get-AdsecDnLabel -DistinguishedName $dn)." }
            if ($problem) { [pscustomobject]@{ _Ids = @($rodc.DistinguishedName, $rodc.sAMAccountName, $dn); 'Read-only domain controller' = $rodc.ShortName; Problem = $problem } }
        }
        $denied = @(@($entry.'msDS-NeverRevealGroup' | Where-Object { $_ }) | ForEach-Object { $sidOfDn[$_] })
        $missing = @($neverReveal.Keys | Where-Object { $denied -notcontains $_ } | ForEach-Object { $neverReveal[$_] })
        if ($missing.Count -gt 0) {
            [pscustomobject]@{ _Ids = @($rodc.DistinguishedName, $rodc.sAMAccountName); 'Read-only domain controller' = $rodc.ShortName; Problem = "The Denied list does not include: $($missing -join ', ')." }
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3017' -Rows $rows `
        -PassSummary 'Well done. No read-only domain controller allows caching of privileged or broad groups, and all keep the default Denied list.' `
        -FailSummary '{0} problem(s) were found in read-only domain controller password replication policies.')
}
