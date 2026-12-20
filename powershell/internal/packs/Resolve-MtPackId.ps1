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
       a github.com URL or a folder. owner/repo alone names the one pack installed from that repository.

    Returns $null when nothing matches. Throws when owner/repo names more than one installed pack.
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
    $byId = $packs | Where-Object { [string]$_.Id -eq $text } | Select-Object -First 1
    if ($byId) { return [string]$byId.Id }

    $builtIn = Get-MtBuiltInPack | Where-Object { $_.Id -eq $text -or ($_.Manifest -and ([string]$_.Manifest.Code).Equals($text, [System.StringComparison]::OrdinalIgnoreCase)) } | Select-Object -First 1
    if ($builtIn) { return [string]$builtIn.Id }

    $byCode = $packs | Where-Object { $_.PSObject.Properties['Code'] -and $_.Code -and ([string]$_.Code).Equals($text, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
    if ($byCode) { return [string]$byCode.Id }

    $source = try { ConvertFrom-MtPackSource -Source $text } catch { $null }
    if (-not $source -or $source.Kind -eq 'BuiltIn' -or -not $source.Display) { return $null }
    # GitHub names are not case-sensitive, and neither are folder paths on Windows and macOS. A folder may be
    # typed with a trailing separator that the recorded path does not have.
    $comparison = if ($source.Kind -eq 'GitHub' -or -not $IsLinux) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
    $trim = { param($path) if ($source.Kind -eq 'Local') { ([string]$path).TrimEnd('/', '\') } else { [string]$path } }
    $display = & $trim $source.Display
    $installed = @($packs | Where-Object { $_.Source -and $_.Source -ne 'builtin' })
    $exact = $installed | Where-Object { (& $trim $_.Source).Equals($display, $comparison) } | Select-Object -First 1
    if ($exact) { return [string]$exact.Id }
    if ($source.Kind -ne 'GitHub' -or $source.Folder) { return $null }

    $fromRepo = @($installed | Where-Object { ([string]$_.Source).StartsWith("$($source.Display)/", $comparison) })
    if ($fromRepo.Count -gt 1) { throw "More than one installed pack comes from $($source.Display): $(($fromRepo | ForEach-Object Id) -join ', '). Name one by its Id or code." }
    if ($fromRepo.Count -eq 1) { return [string]$fromRepo[0].Id }
    $null
}
