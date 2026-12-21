function Resolve-MtPackId {
    <#
    .SYNOPSIS
    Turns a name Uninstall-MtPack is given, a pack's Id, code or source, into the Id of the pack.

    .DESCRIPTION
    Install-MtPack and Invoke-Maester take a pack's code, and Install-MtPack its source, so Uninstall-MtPack takes
    them too (issue #3053). The name is looked up in this order:

    1. the Id of a pack in -Lock;
    2. the Id or code of a pack that ships with Maester (ZTA gives maester.zero-trust-assessment), so the caller
       can say it cannot be uninstalled;
    3. the code of a pack in -Lock, in any case;
    4. the source a pack in -Lock was installed from, written any way Install-MtPack reads it: owner/repo/folder,
       a github.com URL or a folder. A folder that exists is read only as a folder, even when it looks like
       owner/repo. owner/repo alone names the one pack installed from that repository.

    Returns $null when nothing matches. An Id always names its pack. Throws when owner/repo or a folder names more
    than one installed pack, and when the name is the code of one pack and also a folder another pack was
    installed from (nis2 for the code NIS2 and the folder ./nis2): the caller then names the pack by its Id.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $Name,

        # The lock file the packs are installed in.
        [Parameter()]
        [AllowNull()]
        [object] $Lock
    )

    $text = $Name.Trim()
    $packs = @(@($Lock.Packs) | Where-Object { $_ })
    # An Id names one pack, even when a folder has the same name.
    $byId = $packs | Where-Object { [string]$_.Id -eq $text } | Select-Object -First 1
    if (-not $byId) { $byId = Get-MtBuiltInPack | Where-Object Id -EQ $text | Select-Object -First 1 }
    if ($byId) { return [string]$byId.Id }

    $byCode = Get-MtBuiltInPack | Where-Object { $_.Manifest -and ([string]$_.Manifest.Code).Equals($text, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
    if (-not $byCode) { $byCode = $packs | Where-Object { $_.PSObject.Properties['Code'] -and $_.Code -and ([string]$_.Code).Equals($text, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1 }
    $nameId = if ($byCode) { [string]$byCode.Id }
    $isFolder = Test-Path -LiteralPath $text -PathType Container
    if ($nameId -and -not $isFolder) { return $nameId }

    $installed = @($packs | Where-Object { $_.Source -and $_.Source -ne 'builtin' })
    # Folder paths are not case-sensitive on Windows and macOS, and may be typed with a trailing separator.
    $pathComparison = if ($IsLinux) { [System.StringComparison]::Ordinal } else { [System.StringComparison]::OrdinalIgnoreCase }
    $samePath = { param($a, $b) ([string]$a).TrimEnd('/', '\').Equals(([string]$b).TrimEnd('/', '\'), $pathComparison) }

    # A folder that exists names only a pack installed from it, even when it reads like owner/repo (packs/sample).
    if ($isFolder) {
        $full = (Resolve-Path -LiteralPath $text).Path
        $local = @($installed | Where-Object { & $samePath $_.Source $full })
        $others = @($local | Where-Object { [string]$_.Id -ne $nameId })
        if ($nameId -and $others) {
            throw "$text names more than one pack: $nameId by its code, and $(($others | ForEach-Object Id) -join ', ') installed from the folder $full. Name the pack by its Id."
        }
        if ($nameId) { return $nameId }
        if ($local.Count -gt 1) { throw "More than one installed pack comes from the folder $full`: $(($local | ForEach-Object Id) -join ', '). Name one by its Id." }
        if ($local.Count -eq 1) { return [string]$local[0].Id }
        return $null
    }

    $source = try { ConvertFrom-MtPackSource -Source $text } catch { $null }
    if (-not $source -or $source.Kind -eq 'BuiltIn' -or -not $source.Display) { return $null }
    if ($source.Kind -eq 'Local') {
        $local = $installed | Where-Object { & $samePath $_.Source $source.Display } | Select-Object -First 1
        if ($local) { return [string]$local.Id }
        return $null
    }

    # GitHub owner and repository names are not case-sensitive; a folder in the repository is.
    $repo = "github.com/$($source.Owner)/$($source.Repo)"
    $fromRepo = @($installed | Where-Object {
            $s = [string]$_.Source
            $s.StartsWith($repo, [System.StringComparison]::OrdinalIgnoreCase) -and ($s.Length -eq $repo.Length -or $s[$repo.Length] -eq '/')
        })
    if ($source.Folder) {
        $inFolder = $fromRepo | Where-Object { ([string]$_.Source).Substring($repo.Length).Equals("/$($source.Folder)", [System.StringComparison]::Ordinal) } | Select-Object -First 1
        if ($inFolder) { return [string]$inFolder.Id }
        return $null
    }
    if ($fromRepo.Count -gt 1) { throw "More than one installed pack comes from $repo`: $(($fromRepo | ForEach-Object Id) -join ', '). Name one by its Id or code." }
    if ($fromRepo.Count -eq 1) { return [string]$fromRepo[0].Id }
    $null
}
