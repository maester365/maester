function Register-MtDiscoveredFramework {
    <#
    .SYNOPSIS
    Keeps the frameworks that discovery selected from custom and pack suites, so that the run's result can list them.

    .DESCRIPTION
    Discovery reads the frameworks of every suite it finds (Get-MtFrameworkIndex). The frameworks shipped with
    Maester are listed in a result's Frameworks (Get-MtResultFramework) from Get-MtBuiltInFramework; a framework
    declared by a custom suite or a Maester Pack is known only to the discovery that read it. This keeps, for the
    current run ($__MtSession, reset by Clear-ModuleVariable), the framework the index selected for each key: the
    one the tests' Benchmark comes from.

    One run can discover several times (its custom tests, then each pack), and each discovery resolves its own
    tests' Benchmark against its own framework files. So a key has one rule for the whole run:

    - The same framework file again (a later discovery of the same suite) replaces the entry, or removes it when
      that file is no longer valid, so a run never lists a catalogue its discovery rejected.
    - A different valid framework file with a key the run already registered is a conflict: the tests of each suite
      keep the Benchmark of their own file, but the result lists neither catalogue for that key, for the rest of
      the run, and a warning names both files. An invalid declaration does not conflict with another file because
      its discovery gives its tests no Benchmark.
    #>
    [CmdletBinding()]
    param(
        # The frameworks the index selected (the ByKey values of Get-MtFrameworkIndex), without the shipped ones.
        [Parameter()] [AllowNull()] [AllowEmptyCollection()] [object[]] $Framework = @()
    )

    if ($null -eq $__MtSession.DiscoveredFramework) {
        $__MtSession.DiscoveredFramework = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    }
    $registry = $__MtSession.DiscoveredFramework
    foreach ($candidate in @($Framework | Where-Object { $null -ne $_ })) {
        if (-not $candidate.Key) { continue }
        $key = [string]$candidate.Key
        $file = if ($candidate.File) { [string]$candidate.File } else { $null }
        # Invalid declarations do not contribute a catalogue. If this is a later discovery of the same file,
        # remove its previous entry; a different invalid file neither conflicts with nor replaces a valid one.
        if (-not $file -or -not $candidate.IsValid) {
            $existing = $null
            if ($registry.TryGetValue($key, [ref] $existing) -and
                -not ($existing.PSObject.Properties['Conflict'] -and $existing.Conflict) -and
                [string]::Equals([string]$existing.File, $file, [System.StringComparison]::OrdinalIgnoreCase)) {
                $null = $registry.Remove($key)
            }
            continue
        }
        $existing = $null
        if ($registry.TryGetValue($key, [ref] $existing)) {
            if ($existing.PSObject.Properties['Conflict'] -and $existing.Conflict) { continue }
            if ($file -and -not [string]::Equals([string]$existing.File, $file, [System.StringComparison]::OrdinalIgnoreCase)) {
                $registry[$key] = [pscustomobject]@{ Key = $key; Conflict = $true; File = $existing.File; IsValid = $false }
                Write-Warning "The framework '$key' is declared by both '$($existing.File)' and '$file' in this run. The tests of each suite keep the Benchmark of their own file, but the report lists neither catalogue: give one of the frameworks another key."
                continue
            }
        }
        $registry[$key] = $candidate
    }
}
