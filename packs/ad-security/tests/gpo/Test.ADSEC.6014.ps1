function Test-MtAdsecGpoFilePermission {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that can change the files or folders of Group Policy objects in SYSVOL.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6014',
        Title        = 'Only Tier 0 principals should be able to change Group Policy files in SYSVOL',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'GroupPolicy',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1484.001', 'T1222.001'),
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
    $fileRights = 'Full control', 'Write', 'Append', 'Change permissions', 'Take ownership', 'Owner'
    $folderRights = 'Full control', 'Create files', 'Change permissions', 'Take ownership', 'Owner'
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $items = 0
    $rows = foreach ($policy in $policies) {
        if (-not $policy.Readable) { Add-AdsecSysvolReadError -Unreadable $unreadable -Policy $policy; continue }
        $writers = [ordered]@{}
        $queue = [System.Collections.Generic.Queue[string]]::new()
        $queue.Enqueue($policy.FileSysPath)
        while ($queue.Count -gt 0) {
            $folder = $queue.Dequeue()
            $entries = @([pscustomobject]@{ Path = $folder; IsFolder = $true })
            try {
                foreach ($child in @(Get-ChildItem -LiteralPath $folder -Force -ErrorAction Stop)) {
                    if ($child.PSIsContainer) {
                        if (-not ($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { $queue.Enqueue($child.FullName) }
                    } else {
                        $entries += [pscustomobject]@{ Path = $child.FullName; IsFolder = $false }
                    }
                }
            } catch {
                $unchecked.Add("$folder ($($_.Exception.Message))")
                continue
            }
            foreach ($entry in $entries) {
                $acl = try { Get-Acl -LiteralPath $entry.Path -ErrorAction Stop } catch { $unchecked.Add("$($entry.Path) ($($_.Exception.Message))"); $null }
                if ($null -eq $acl) { continue }
                $items++
                $wanted = if ($entry.IsFolder) { $folderRights } else { $fileRights }
                $found = ConvertFrom-AdsecFileAcl -Acl $acl -Privileged $privileged
                foreach ($sid in $found.Keys) {
                    $rights = @($found[$sid] | Where-Object { $_ -in $wanted })
                    if ($rights.Count -eq 0) { continue }
                    if (-not $writers.Contains($sid)) { $writers[$sid] = [pscustomobject]@{ Rights = [System.Collections.Generic.List[string]]::new(); Paths = [System.Collections.Generic.List[string]]::new() } }
                    foreach ($right in $rights) { if (-not $writers[$sid].Rights.Contains($right)) { $writers[$sid].Rights.Add($right) } }
                    $relative = $entry.Path.Substring($policy.FileSysPath.Length).TrimStart('\')
                    $writers[$sid].Paths.Add($(if ($relative) { $relative } else { '(GPO folder)' }))
                }
            }
        }
        foreach ($sid in $writers.Keys) {
            [pscustomobject]@{
                _Ids        = @($policy.DistinguishedName, $policy.Guid, $policy.DisplayName, $sid, (Resolve-AdsecSid -Sid $sid))
                GPO         = $policy.DisplayName
                'Linked to' = $critical[$policy.Guid.ToLowerInvariant()]
                Principal   = Get-AdsecPrincipalLabel -Sid $sid
                Rights      = $writers[$sid].Rights -join ', '
                Items       = Format-AdsecList -Value $writers[$sid].Paths -Max 3
            }
        }
    }
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6014' -Rows $rows -Unreadable $unreadable -Unchecked $unchecked `
        -NothingFound 'No GPO file or folder that was read can be changed outside Tier 0' `
        -PassSummary "Well done. Only Tier 0 principals can change the $items file(s) and folder(s) of the Group Policy objects in SYSVOL." `
        -FailSummary '{0} principal(s) outside Tier 0 can change the files of a Group Policy object, and so its settings.')
}
