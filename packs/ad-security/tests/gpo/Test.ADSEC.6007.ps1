function Test-MtAdsecGpoScriptPath {
    <#
    .SYNOPSIS
    Lists startup, shutdown, logon and logoff scripts set by Group Policy that principals outside Tier 0 can change, or that point to a server name that does not resolve.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6007',
        Title        = 'Scripts run by Group Policy should be changeable only by Tier 0 principals',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'GroupPolicy',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1037.003', 'T1484.001'),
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
    $sources = @(
        [pscustomobject]@{ File = 'Machine\Scripts\scripts.ini'; Folder = 'Machine\Scripts'; Kind = '' }
        [pscustomobject]@{ File = 'Machine\Scripts\psscripts.ini'; Folder = 'Machine\Scripts'; Kind = 'PowerShell ' }
        [pscustomobject]@{ File = 'User\Scripts\scripts.ini'; Folder = 'User\Scripts'; Kind = '' }
        [pscustomobject]@{ File = 'User\Scripts\psscripts.ini'; Folder = 'User\Scripts'; Kind = 'PowerShell ' }
    )
    $scripts = 0
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        foreach ($source in $sources) {
            try {
                $ini = Read-AdsecGpoFile -Policy $policy -RelativePath $source.File -Format Ini
            } catch {
                Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy -Message "$($source.File): $($_.Exception.Message)"
                continue
            }
            if ($null -eq $ini) { continue }
            foreach ($section in 'Startup', 'Shutdown', 'Logon', 'Logoff') {
                $entries = $ini[$section]
                if ($null -eq $entries) { continue }
                foreach ($key in @($entries.Keys | Where-Object { $_ -match '^\d+CmdLine$' })) {
                    $index = $key -replace 'CmdLine$', ''
                    $command = [string]$entries[$key]
                    if (-not $command) { continue }
                    $scripts++
                    $parameters = [string]$entries["${index}Parameters"]
                    $scriptFolder = Join-Path $policy.FileSysPath (Join-Path $source.Folder $section)
                    foreach ($path in Get-AdsecGpoPathCandidate -Command $command -Parameters $parameters -ScriptFolder $scriptFolder) {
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
                                _Ids        = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName, $path) + @(if ($item.Sid) { $item.Sid; Resolve-AdsecSid -Sid $item.Sid })
                                GPO         = $policy.DisplayName
                                'Linked to' = $critical[$policy.Guid.ToLowerInvariant()]
                                Script      = "$($source.Kind)$section"
                                Path        = $path
                                Principal   = $item.Principal
                                Problem     = $item.Problem
                            }
                        }
                    }
                }
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6007' -Rows $rows -Unreadable $unreadable -Unchecked $unchecked `
        -NothingFound 'No script that could be checked can be changed outside Tier 0' `
        -PassSummary "Well done. None of the $scripts script(s) set by Group Policy can be changed by principals outside Tier 0." `
        -FailSummary '{0} problem(s) found with scripts run by Group Policy: whoever can change them runs code on every computer or user the GPO applies to.')
}
