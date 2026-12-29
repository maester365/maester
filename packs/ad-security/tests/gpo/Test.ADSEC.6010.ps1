function Test-MtAdsecGpoReversibleEncryption {
    <#
    .SYNOPSIS
    Lists Group Policy objects that turn on storing passwords using reversible encryption.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6010',
        Title        = 'Group Policy should not store passwords using reversible encryption',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'authentication',
        ResourceType = 'GroupPolicy',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1003.006', 'T1003.003'),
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
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        try {
            $ini = Read-AdsecGpoFile -Policy $policy -RelativePath 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' -Format Ini
        } catch {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message "GptTmpl.inf: $($_.Exception.Message)"
            continue
        }
        if ($null -eq $ini -or $null -eq $ini['System Access']) { continue }
        $access = $ini['System Access']
        if (-not $access.ContainsKey('ClearTextPassword') -or ([string]$access['ClearTextPassword']).Trim() -ne '1') { continue }
        $linked = $critical[$policy.Guid.ToLowerInvariant()]
        [pscustomobject]@{
            _Ids        = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName)
            GPO         = $policy.DisplayName
            'Linked to' = $linked
            Setting     = 'Store passwords using reversible encryption = Enabled'
            Applies     = if ($linked -match 'Domain(,|$)') { 'Every domain account (domain password policy)' } else { 'Local accounts of the computers it applies to' }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6010' -Rows $rows -Unreadable $unreadable `
        -NothingFound 'No GPO that was read stores passwords using reversible encryption' `
        -PassSummary 'Well done. No Group Policy object stores passwords using reversible encryption.' `
        -FailSummary '{0} Group Policy object(s) store passwords using reversible encryption, so the passwords can be recovered in clear text.')
}
