function Test-MtAdsecGpoLlmnr {
    <#
    .SYNOPSIS
    Lists Group Policy objects that turn on Link-Local Multicast Name Resolution (LLMNR).
    #>
    [MaesterTest(
        Id           = 'ADSEC.6009',
        Title        = 'Group Policy should not turn on LLMNR',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'infrastructure',
        ResourceType = 'GroupPolicy',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1557.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:groupPolicyContainer:ReadProperty', 'ActiveDirectory:File:SYSVOL:Read'),
        Tag          = ('ADSEC', 'GroupPolicy', 'SYSVOL')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads SYSVOL over SMB, which needs Windows.'
        return $null
    }
    $policies = @(Get-AdsecSysvolPolicy)
    if ($policies.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No Group Policy objects could be read from the domain, so this could not be checked.') }
    $critical = Get-AdsecCriticalGpoLink
    $unreadable = [System.Collections.Generic.List[object]]::new()
    $turnedOff = 0
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        try {
            $values = @(Get-AdsecGpoRegistryValue -Policy $policy -Key 'Software\Policies\Microsoft\Windows NT\DNSClient' -ValueName 'EnableMulticast')
        } catch {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message "Registry settings: $($_.Exception.Message)"
            continue
        }
        foreach ($value in $values) {
            $number = $value.Value -as [uint64]
            if ($null -eq $number) { continue }
            if ($number -eq 0) { $turnedOff++; continue }
            [pscustomobject]@{
                _Ids           = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName)
                GPO            = $policy.DisplayName
                'Linked to'    = $critical[$policy.Guid.ToLowerInvariant()]
                Setting        = 'Turn off multicast name resolution = Disabled (EnableMulticast = 1)'
                'Set through'  = $value.Source
            }
        }
    }
    $note = if ($turnedOff -eq 0) { 'No GPO that was read turns LLMNR off. Windows uses it unless a policy turns it off, so consider a GPO linked to the domain that sets **Turn off multicast name resolution** to **Enabled**.' }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6009' -Rows $rows -Unreadable $unreadable -Note $note `
        -NothingFound 'No GPO that was read turns LLMNR on' `
        -PassSummary 'Well done. No Group Policy object turns on LLMNR.' `
        -FailSummary '{0} Group Policy setting(s) turn on LLMNR, which lets anyone on the local network answer name lookups and capture credentials.')
}
