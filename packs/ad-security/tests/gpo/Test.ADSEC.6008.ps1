function Test-MtAdsecGpoShortcutTarget {
    <#
    .SYNOPSIS
    Lists shortcuts set by Group Policy Preferences whose target on a share can be changed by principals outside Tier 0, or whose server name does not resolve.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6008',
        Title        = 'Shortcuts deployed by Group Policy should point to files only Tier 0 principals can change',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'access-control',
        ResourceType = 'GroupPolicy',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1547.009', 'T1484.001'),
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
    $pathCache = @{}
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $shortcuts = 0
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        try {
            $items = @(Get-AdsecGpoPreferenceItem -Policy $policy -File 'Shortcuts\Shortcuts.xml' -Element 'Shortcut')
        } catch {
            Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message "Shortcuts.xml: $($_.Exception.Message)"
            continue
        }
        foreach ($shortcut in $items) {
            $properties = $shortcut.Properties
            if ($null -eq $properties -or $properties.GetAttribute('targetType') -eq 'URL') { continue }
            $target = $properties.GetAttribute('targetPath')
            if (-not $target) { continue }
            $shortcuts++
            $name = if ($properties.GetAttribute('shortcutPath')) { $properties.GetAttribute('shortcutPath') } else { $shortcut.Element.GetAttribute('name') }
            foreach ($path in Get-AdsecGpoPathCandidate -Command $target -Parameters $properties.GetAttribute('arguments')) {
                if (-not $pathCache.ContainsKey($path)) { $pathCache[$path] = Get-AdsecPathWriter -Path $path -Privileged $privileged }
                $check = $pathCache[$path]
                if ($null -eq $forestDomains) { $forestDomains = @(Get-AdsecForestDnsName) }
                $foreign = Get-AdsecForeignHost -Path $path -ForestDomain $forestDomains
                if ($check.Status -eq 'Unreachable' -and -not $foreign) { $unchecked.Add("$path ($($check.Error))"); continue }
                $found = @(
                    if ($foreign) { [pscustomobject]@{ Sid = $null; Principal = "Administrators of $foreign"; Problem = 'The server is outside this forest' } }
                    if ($check.Status -eq 'HostNotFound') {
                        [pscustomobject]@{ Sid = $null; Principal = 'Anyone who can register the name'; Problem = 'The server name does not resolve' }
                    } elseif ($check.Status -eq 'Read') {
                        foreach ($writer in $check.Writers) { [pscustomobject]@{ Sid = $writer.Sid; Principal = (Get-AdsecPrincipalLabel -Sid $writer.Sid); Problem = "Can change it: $($writer.Rights -join ', ')" } }
                    }
                )
                foreach ($item in $found) {
                    [pscustomobject]@{
                        _Ids         = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName, $path, $name) + @(if ($item.Sid) { $item.Sid; Resolve-AdsecSid -Sid $item.Sid })
                        GPO          = $policy.DisplayName
                        'Linked to'  = $critical[$policy.Guid.ToLowerInvariant()]
                        'Applies to' = $shortcut.Scope
                        Shortcut     = $name
                        Target       = $path
                        Principal    = $item.Principal
                        Problem      = $item.Problem
                    }
                }
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6008' -Rows $rows -Unreadable $unreadable -Unchecked $unchecked `
        -NothingFound 'No shortcut target that could be checked can be changed outside Tier 0' `
        -PassSummary "Well done. None of the $shortcuts shortcut(s) set by Group Policy point to a file that principals outside Tier 0 can change." `
        -FailSummary '{0} problem(s) found with shortcut targets set by Group Policy: whoever can change a target runs code as each user who opens the shortcut.')
}
