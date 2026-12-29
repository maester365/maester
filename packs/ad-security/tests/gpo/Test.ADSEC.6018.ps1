function Test-MtAdsecGpoWsusHttp {
    <#
    .SYNOPSIS
    Lists Group Policy objects that point Windows Update to a WSUS server over plain HTTP, turn off TLS certificate pinning for update scans, or let scans use the signed-in user's proxy.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6018',
        Title        = 'Group Policy should point computers to WSUS over HTTPS',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'devices',
        ResourceType = 'GroupPolicy',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1557', 'T1072'),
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
    $key = 'Software\Policies\Microsoft\Windows\WindowsUpdate'
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        $found = [System.Collections.Generic.List[object]]::new()
        try {
            $useServer = @(Get-AdsecGpoRegistryValue -Policy $policy -Key "$key\AU" -ValueName 'UseWUServer')
            $turnedOff = $useServer.Count -gt 0 -and @($useServer | Where-Object { ($_.Value -as [int]) -ne 0 }).Count -eq 0
            if (-not $turnedOff) {
                foreach ($name in 'WUServer', 'WUStatusServer', 'UpdateServiceUrlAlternate') {
                    foreach ($value in @(Get-AdsecGpoRegistryValue -Policy $policy -Key $key -ValueName $name)) {
                        if ([string]$value.Value -match '^\s*http://') { $found.Add([pscustomobject]@{ Setting = "$name = $($value.Value)"; Problem = 'Updates are fetched over plain HTTP'; Source = $value.Source }) }
                    }
                }
            }
            foreach ($value in @(Get-AdsecGpoRegistryValue -Policy $policy -Key $key -ValueName 'DoNotEnforceEnterpriseTLSCertPinningForUpdateDetection')) {
                if (($value.Value -as [int]) -eq 1) { $found.Add([pscustomobject]@{ Setting = 'DoNotEnforceEnterpriseTLSCertPinningForUpdateDetection = 1'; Problem = 'TLS certificate pinning for update scans is off'; Source = $value.Source }) }
            }
            foreach ($value in @(Get-AdsecGpoRegistryValue -Policy $policy -Key $key -ValueName 'SetProxyBehaviorForUpdateDetection')) {
                if (($value.Value -as [int]) -eq 1) { $found.Add([pscustomobject]@{ Setting = 'SetProxyBehaviorForUpdateDetection = 1'; Problem = 'Update scans can use the signed-in user''s proxy'; Source = $value.Source }) }
            }
        } catch {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message "Registry settings: $($_.Exception.Message)"
            continue
        }
        foreach ($item in $found) {
            [pscustomobject]@{
                _Ids          = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName)
                GPO           = $policy.DisplayName
                'Linked to'   = $critical[$policy.Guid.ToLowerInvariant()]
                Setting       = $item.Setting
                Problem       = $item.Problem
                'Set through' = $item.Source
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6018' -Rows $rows -Unreadable $unreadable `
        -NothingFound 'No GPO that was read points Windows Update to WSUS over HTTP or weakens its protection' `
        -PassSummary 'Well done. No Group Policy object points Windows Update to WSUS over plain HTTP or weakens how update scans are protected.' `
        -FailSummary '{0} Group Policy setting(s) let someone on the network tamper with the updates computers install from WSUS.')
}
