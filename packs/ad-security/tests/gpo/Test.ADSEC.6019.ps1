function Test-MtAdsecDcAuditPolicy {
    <#
    .SYNOPSIS
    Works out the advanced audit policy that GPOs linked to the domain and the Domain Controllers OU apply to domain controllers, and lists each subcategory below the stricter of the CIS benchmark and Microsoft Defender for Identity, and the setting that makes the subcategories take effect.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6019',
        Title        = 'Group Policy should turn on the audit subcategories that domain controllers need',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'logging-and-detection',
        ResourceType = 'GroupPolicy',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1685.001'),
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
    $order = @(Get-AdsecDcGpoOrder)
    if ($order.Count -eq 1 -and $null -eq $order[0]) { return (Complete-AdsecInvestigate -Reason 'The Group Policy links of the domain and the Domain Controllers OU could not be read.') }
    $policies = @{}
    foreach ($policy in @(Get-AdsecSysvolPolicy)) { if ($policy) { $policies[$policy.Guid.ToLowerInvariant()] = $policy } }
    $unreadable = [System.Collections.Generic.List[object]]::new()
    # Each subcategory with the audit bits required (1 success, 2 failure): the stricter of CIS and Defender for Identity.
    $wanted = @(
        [pscustomobject]@{ Name = 'Credential Validation'; Guid = '0cce923f-69ae-11d9-bed3-505054503030'; Need = 3; Source = 'CIS 17.1.1; MDI' }
        [pscustomobject]@{ Name = 'Kerberos Authentication Service'; Guid = '0cce9242-69ae-11d9-bed3-505054503030'; Need = 3; Source = 'CIS 17.1.2' }
        [pscustomobject]@{ Name = 'Kerberos Service Ticket Operations'; Guid = '0cce9240-69ae-11d9-bed3-505054503030'; Need = 3; Source = 'CIS 17.1.3' }
        [pscustomobject]@{ Name = 'Computer Account Management'; Guid = '0cce9236-69ae-11d9-bed3-505054503030'; Need = 3; Source = 'CIS 17.2.2 (Success); MDI' }
        [pscustomobject]@{ Name = 'Distribution Group Management'; Guid = '0cce9238-69ae-11d9-bed3-505054503030'; Need = 3; Source = 'CIS 17.2.3 (Success); MDI' }
        [pscustomobject]@{ Name = 'Other Account Management Events'; Guid = '0cce923a-69ae-11d9-bed3-505054503030'; Need = 1; Source = 'CIS 17.2.4' }
        [pscustomobject]@{ Name = 'Security Group Management'; Guid = '0cce9237-69ae-11d9-bed3-505054503030'; Need = 3; Source = 'CIS 17.2.5 (Success); MDI' }
        [pscustomobject]@{ Name = 'User Account Management'; Guid = '0cce9235-69ae-11d9-bed3-505054503030'; Need = 3; Source = 'CIS 17.2.6; MDI' }
        [pscustomobject]@{ Name = 'Directory Service Access'; Guid = '0cce923b-69ae-11d9-bed3-505054503030'; Need = 3; Source = 'CIS 17.4.1 (Failure); MDI' }
        [pscustomobject]@{ Name = 'Directory Service Changes'; Guid = '0cce923c-69ae-11d9-bed3-505054503030'; Need = 3; Source = 'CIS 17.4.2 (Success); MDI' }
        [pscustomobject]@{ Name = 'Security System Extension'; Guid = '0cce9211-69ae-11d9-bed3-505054503030'; Need = 3; Source = 'CIS 17.9.4 (Success); MDI' }
    )
    $labels = @{ 0 = 'No auditing'; 1 = 'Success'; 2 = 'Failure'; 3 = 'Success and Failure' }
    $forceKey = 'MACHINE\System\CurrentControlSet\Control\Lsa\SCENoApplyLegacyAuditPolicy'
    # The winning setting for each subcategory, and for the force option: from the GPO with the highest
    # precedence that sets it.
    $effective = @{}
    $force = $null
    foreach ($link in $order) {
        if ($link.ComputerDisabled) { continue }
        $policy = $policies[$link.Guid]
        if ($null -eq $policy) { continue }
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        try {
            $entries = @(Read-AdsecGpoFile -Policy $policy -RelativePath 'Machine\Microsoft\Windows NT\Audit\audit.csv' -Format Csv)
            $ini = Read-AdsecGpoFile -Policy $policy -RelativePath 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' -Format Ini
        } catch {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message $_.Exception.Message
            continue
        }
        foreach ($entry in $entries) {
            if ($null -eq $entry) { continue }
            $guid = ([string]$entry.'Subcategory GUID').Trim('{', '}', ' ').ToLowerInvariant()
            $item = @($wanted | Where-Object { $_.Guid -eq $guid -or "Audit $($_.Name)" -eq [string]$entry.Subcategory })[0]
            if ($null -eq $item -or $effective.ContainsKey($item.Name)) { continue }
            $value = [string]$entry.'Setting Value' -as [int]
            if ($null -eq $value) { continue }
            $effective[$item.Name] = [pscustomobject]@{ Value = $value; Gpo = $policy.DisplayName; Scope = $link.Scope }
        }
        if ($null -eq $force -and $ini -and $ini['Registry Values'] -and $ini['Registry Values'].ContainsKey($forceKey)) {
            $force = [pscustomobject]@{ Value = (([string]$ini['Registry Values'][$forceKey]) -split ',', 2)[-1].Trim().Trim('"'); Gpo = $policy.DisplayName; Scope = $link.Scope }
        }
    }
    $rows = @(
        foreach ($item in $wanted) {
            $setting = $effective[$item.Name]
            $value = if ($setting) { $setting.Value } else { 0 }
            if (($value -band $item.Need) -eq $item.Need) { continue }
            [pscustomobject]@{
                _Ids       = @($item.Name, $item.Guid)
                Setting    = $item.Name
                Applied    = if ($setting) { $labels[$value] } else { 'Not set by Group Policy' }
                'Set by'   = if ($setting) { "$($setting.Gpo) ($($setting.Scope))" } else { '' }
                Required   = if ($item.Need -eq 3) { 'Success and Failure' } else { "Include $($labels[$item.Need])" }
                Source     = $item.Source
            }
        }
        if ($null -eq $force -or $force.Value -ne '1') {
            [pscustomobject]@{
                _Ids       = @('SCENoApplyLegacyAuditPolicy')
                Setting    = 'Audit: Force audit policy subcategory settings to override audit policy category settings'
                Applied    = if ($null -eq $force) { 'Not set by Group Policy' } else { 'Disabled' }
                'Set by'   = if ($force) { "$($force.Gpo) ($($force.Scope))" } else { '' }
                Required   = 'Enabled'
                Source     = 'CIS 2.3.2.1'
            }
        }
    )
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6019' -Rows $rows -Unreadable $unreadable `
        -NothingFound 'The GPOs that could be read meet every audit requirement checked' `
        -PassSummary "Well done. The GPOs that apply to domain controllers ($($order.Count) link(s)) audit every subcategory as the stricter of CIS and Defender for Identity requires, and make the subcategories take effect." `
        -FailSummary '{0} audit setting(s) that domain controllers need are not set, or set weaker, by Group Policy, so Kerberos, account and directory changes may leave no record.')
}
