function Test-MtAdsecSysvolExecutableChange {
    <#
    .SYNOPSIS
    Lists programs and scripts in SYSVOL created or changed within the change window.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6011',
        Title        = 'Executable files created or changed in SYSVOL should be expected',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'infrastructure',
        ResourceType = 'GroupPolicy',
        Severity     = 'Info',
        Mitre        = ('T1484.001', 'T1037.003'),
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
    $window = Get-AdsecChangeWindow
    $first = @($policies | Where-Object Readable | Select-Object -First 1)
    if ($first.Count -eq 0) { return (Complete-AdsecInvestigate -Reason ("SYSVOL could not be read, so its files could not be checked.`n`n" + (Format-AdsecSysvolProblem -Unreadable $policies))) }
    # A GPO's folder is <SYSVOL>\<domain>\Policies\{GUID}: scan <SYSVOL>\<domain>, which also holds the scripts (NETLOGON) folder.
    $root = Split-Path (Split-Path $first[0].FileSysPath -Parent) -Parent
    $names = @{}
    foreach ($policy in $policies) { $names[$policy.Guid.ToLowerInvariant()] = $policy.DisplayName }
    $extensions = '.exe', '.dll', '.com', '.scr', '.cpl', '.ocx', '.sys', '.msi', '.msp', '.bat', '.cmd', '.ps1', '.psm1', '.psd1', '.vbs', '.vbe', '.js', '.jse', '.wsf', '.wsh', '.hta', '.lnk', '.jar'
    $unchecked = [System.Collections.Generic.List[string]]::new()
    $found = [System.Collections.Generic.List[object]]::new()
    $queue = [System.Collections.Generic.Queue[string]]::new()
    $queue.Enqueue($root)
    while ($queue.Count -gt 0) {
        $folder = $queue.Dequeue()
        try {
            $children = @(Get-ChildItem -LiteralPath $folder -Force -ErrorAction Stop)
        } catch {
            $unchecked.Add("$folder ($($_.Exception.Message))")
            continue
        }
        foreach ($child in $children) {
            if ($child.PSIsContainer) {
                # DfsrPrivate is DFS Replication's own staging area, readable only by administrators.
                if ($child.Name -ne 'DfsrPrivate' -and -not ($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { $queue.Enqueue($child.FullName) }
                continue
            }
            if ($child.Extension -notin $extensions) { continue }
            $changed = if ($child.LastWriteTimeUtc -gt $child.CreationTimeUtc) { $child.LastWriteTimeUtc } else { $child.CreationTimeUtc }
            if ($changed -lt $window.Since) { continue }
            $relative = $child.FullName.Substring($root.Length).TrimStart('\')
            $gpo = if ($relative -match '^Policies\\(\{[^}\\]+\})') { $names[$Matches[1].ToLowerInvariant()] }
            $found.Add([pscustomobject]@{
                    _Ids        = @($relative, $child.FullName) + @(if ($gpo) { $gpo })
                    File        = $relative
                    GPO         = $gpo
                    Changed     = $changed.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture) + ' UTC'
                    'Size (KB)' = [math]::Ceiling($child.Length / 1KB)
                    _When       = $changed
                })
        }
    }
    $rows = @($found | Sort-Object _When -Descending | Select-Object -Property * -ExcludeProperty _When)
    return (Complete-AdsecSysvolCheck -TestId 'ADSEC.6011' -Rows $rows -Unchecked $unchecked -NoSort `
        -NothingFound "No executable file in the parts of SYSVOL that were read changed in the last $($window.Days) days" `
        -PassSummary "Well done. No program or script in SYSVOL ($root) was created or changed in the last $($window.Days) days." `
        -FailSummary "{0} program(s) or script(s) in SYSVOL were created or changed in the last $($window.Days) days. Confirm that each change is expected.")
}
