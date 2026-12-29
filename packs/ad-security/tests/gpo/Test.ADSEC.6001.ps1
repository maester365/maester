function Test-MtAdsecGpoAllowsLmHash {
    <#
    .SYNOPSIS
    Checks that no Group Policy object turns on storage of LAN Manager password hashes.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6001',
        Title        = 'Group Policy should not allow LAN Manager password hashes to be stored',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'authentication',
        ResourceType = 'GroupPolicy',
        Severity     = 'High',
        UserImpact   = 'Medium',
        ImplementationCost = 'Medium',
        Mitre        = ('T1003', 'T1110.002'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:groupPolicyContainer:ReadProperty', 'ActiveDirectory:File:SYSVOL:Read'),
        Tag          = ('ADSEC', 'GroupPolicy', 'SYSVOL')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (-not $IsWindows) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This check reads SYSVOL over SMB, which needs Windows.'
        return $null
    }
    if ($null -eq (Get-AdsecLdapContext)) { return (Complete-AdsecNotConnected) }

    $policies = @(Get-AdsecSysvolPolicy)
    if ($policies.Count -eq 0) {
        Add-MtTestResultDetail -Investigate -Result 'No Group Policy objects could be read from the domain, so this could not be checked.'
        return $null
    }

    # In GptTmpl.inf, [Registry Values] holds "<key>=<type>,<data>"; type 4 is REG_DWORD. NoLMHash=0 allows LM hashes.
    $valueName = 'MACHINE\System\CurrentControlSet\Control\Lsa\NoLMHash'
    $exclusions = Get-AdsecExclusion -TestId 'ADSEC.6001'
    $unreadable = [System.Collections.Generic.List[object]]::new()
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { $unreadable.Add($policy); continue }
        $template = Join-Path $policy.FileSysPath 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf'
        if (-not (Test-Path -LiteralPath $template)) { continue }
        try {
            $ini = Get-AdsecIniContent -Path $template
        } catch {
            $policy.Readable = $false
            $policy.ReadError = "${template}: $($_.Exception.Message)"
            $unreadable.Add($policy); continue
        }
        $registryValues = $ini['Registry Values']
        if ($null -eq $registryValues -or -not $registryValues.ContainsKey($valueName)) { continue }
        $data = ($registryValues[$valueName] -split ',', 2)[-1].Trim()
        if ($data -ne '0') { continue }
        if (Test-AdsecExcluded -Exclusion $exclusions -Identifier $policy.DistinguishedName, $policy.Guid, $policy.DisplayName) { continue }
        [pscustomobject]@{
            GPO     = $policy.DisplayName
            GUID    = $policy.Guid
            Setting = 'Network security: Do not store LAN Manager hash value on next password change = Disabled'
        }
    }
    $rows = @($rows | Sort-Object GPO)

    if ($rows.Count -eq 0 -and $unreadable.Count -gt 0) {
        Add-MtTestResultDetail -Investigate -Result ("No GPO that was read allows LM hashes, but not every GPO could be read.`n`n" + (Format-AdsecSysvolProblem -Unreadable $unreadable))
        return $null
    }

    $passed = $rows.Count -eq 0
    $summary = if ($passed) {
        'Well done. No Group Policy object allows LAN Manager password hashes to be stored.'
    } else {
        "$($rows.Count) Group Policy object(s) allow LAN Manager password hashes to be stored."
    }
    if ($unreadable.Count -gt 0) {
        $summary += "`n`n" + (Format-AdsecSysvolProblem -Unreadable $unreadable)
    }
    Add-MtTestResultDetail -Result (Format-AdsecResult -Summary $summary -Rows $rows)
    return $passed
}
