function Test-MtAdsecRogueDomainController {
    <#
    .SYNOPSIS
    Lists NTDS Settings objects and replication service names on computers that are not domain controllers (DCShadow indicators).
    #>
    [MaesterTest(
        Id           = 'ADSEC.9008',
        Title        = 'Only real domain controllers should be registered as domain controllers',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'privileged-access',
        ResourceType = 'DomainController',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1207'),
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

    $domainNc = $context.DefaultNamingContext
    $dcFlags = 0x2000 -bor 0x4000000
    $otherDomains = 0
    $rows = [System.Collections.Generic.List[object]]::new()
    try {
        $dsas = @(Invoke-AdsecLdapSearch -BaseDN "CN=Sites,$($context.ConfigurationNamingContext)" -Filter '(objectClass=nTDSDSA)' -Attributes 'objectClass')
        $spnHolders = @(Invoke-AdsecLdapSearch -BaseDN $domainNc -Filter '(&(objectCategory=computer)(|(servicePrincipalName=E3514235-4B06-11D1-AB04-00C04FC2DCD2/*)(servicePrincipalName=GC/*)))' -Attributes 'sAMAccountName', 'userAccountControl')
    } catch {
        return (Complete-AdsecInvestigate -Reason 'The sites or computer accounts could not be searched.')
    }
    foreach ($dsa in $dsas) {
        $serverDn = $dsa.DistinguishedName -replace '^CN=NTDS Settings,', ''
        $server = Get-AdsecObjectByDn -DistinguishedName $serverDn -Attributes 'cn', 'serverReference'
        $name = if ($server -and $server.cn) { [string]$server.cn } else { Get-AdsecDnLabel -DistinguishedName $serverDn }
        $reference = if ($server) { [string]$server.serverReference } else { '' }
        $indicator = $null
        if (-not $reference) { $indicator = 'NTDS Settings object on a server with no computer account' }
        elseif ($reference -notlike "*,$domainNc") { $otherDomains++ }
        else {
            $computer = Get-AdsecObjectByDn -DistinguishedName $reference -Attributes 'userAccountControl'
            if (-not $computer) { $indicator = 'NTDS Settings object linked to a computer account that does not exist' }
            elseif (-not ((ConvertTo-AdsecUInt32 -Value $computer.userAccountControl) -band $dcFlags)) { $indicator = 'NTDS Settings object linked to a computer that is not a domain controller' }
        }
        if ($indicator) { $rows.Add([pscustomobject]@{ _Ids = @($dsa.DistinguishedName, $name, $reference); Object = $name; Indicator = $indicator; 'Distinguished name' = $dsa.DistinguishedName }) }
    }
    foreach ($computer in $spnHolders) {
        if ((ConvertTo-AdsecUInt32 -Value $computer.userAccountControl) -band $dcFlags) { continue }
        $rows.Add([pscustomobject]@{ _Ids = @($computer.DistinguishedName, [string]$computer.sAMAccountName); Object = $computer.sAMAccountName; Indicator = 'Replication or global catalog service name on a computer that is not a domain controller'; 'Distinguished name' = $computer.DistinguishedName })
    }
    $note = if ($otherDomains -gt 0) { "$otherDomains domain controller(s) of other domains in the forest were not checked; run the pack against those domains too." }
    return (Complete-AdsecCheck -TestId 'ADSEC.9008' -Rows $rows -Note $note `
        -PassSummary "Well done. The $($dsas.Count) registered domain controller(s) are real, and no other computer carries replication service names." `
        -FailSummary '{0} sign(s) of a computer registered as a domain controller without being one (DCShadow).')
}
