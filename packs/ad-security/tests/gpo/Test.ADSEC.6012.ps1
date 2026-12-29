function Test-MtAdsecGpoDcLogonRight {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that Group Policy allows to sign in to domain controllers locally or through Remote Desktop.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6012',
        Title        = 'Group Policy should let only Tier 0 principals sign in to domain controllers',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'GroupPolicy',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1021.001', 'T1078.002'),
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
    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $rightNames = [ordered]@{
        SeInteractiveLogonRight       = 'Allow log on locally'
        SeRemoteInteractiveLogonRight = 'Allow log on through Remote Desktop Services'
    }
    # Enterprise Domain Controllers and SYSTEM may sign in locally (CIS allows Enterprise Domain Controllers).
    $allowed = 'S-1-5-9', 'S-1-5-18'
    # GPOs linked to the Domain Controllers OU win over GPOs linked to the domain (unless a domain link is
    # enforced), so a right set by a domain-linked GPO counts only when no GPO on the Domain Controllers OU sets it.
    $grants = [System.Collections.Generic.List[object]]::new()
    foreach ($policy in $policies) {
        $linked = $critical[$policy.Guid.ToLowerInvariant()]
        if (-not $linked) { continue }
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        try {
            $ini = Read-AdsecGpoFile -Policy $policy -RelativePath 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' -Format Ini
        } catch {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message "GptTmpl.inf: $($_.Exception.Message)"
            continue
        }
        if ($null -eq $ini -or $null -eq $ini['Privilege Rights']) { continue }
        foreach ($right in $rightNames.Keys) {
            if (-not $ini['Privilege Rights'].ContainsKey($right)) { continue }
            $grants.Add([pscustomobject]@{ Policy = $policy; Linked = $linked; OnDcOu = $linked -like '*Domain Controllers OU*'; Right = $right; Members = [string]$ini['Privilege Rights'][$right] })
        }
    }
    $rows = foreach ($grant in $grants) {
        if (-not $grant.OnDcOu -and @($grants | Where-Object { $_.OnDcOu -and $_.Right -eq $grant.Right }).Count -gt 0) { continue }
        foreach ($member in ($grant.Members -split ',')) {
            $member = $member.Trim()
            if (-not $member) { continue }
            if ($member.StartsWith('*')) {
                $sid = $member.Substring(1)
                if ($sid -in $allowed -or (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged -AsTrustee)) { continue }
                $principal = Get-AdsecPrincipalLabel -Sid $sid
                $ids = @($sid, (Resolve-AdsecSid -Sid $sid))
            } else {
                $principal = "$member (a name, not a SID)"
                $ids = @($member)
            }
            [pscustomobject]@{
                _Ids        = @($grant.Policy.DistinguishedName, $grant.Policy.Guid, $grant.Policy.DisplayName) + $ids
                GPO         = $grant.Policy.DisplayName
                'Linked to' = $grant.Linked
                Right       = "$($rightNames[$grant.Right]) ($($grant.Right))"
                Principal   = $principal
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6012' -Rows $rows -Unreadable $unreadable `
        -NothingFound 'No GPO that was read lets principals outside Tier 0 sign in to domain controllers' `
        -PassSummary 'Well done. Group Policy lets only Tier 0 principals sign in to domain controllers.' `
        -FailSummary '{0} grant(s) in Group Policy let principals outside Tier 0 sign in to domain controllers.')
}
