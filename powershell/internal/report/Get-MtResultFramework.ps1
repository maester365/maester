function Get-MtResultFramework {
    <#
    .SYNOPSIS
    Builds the Frameworks list of a result: the catalogue of each framework the rows map to.

    .DESCRIPTION
    A row names requirements through Benchmark and Control, but a report also needs the requirements that no
    test checks and a framework's name, version and size, so that it can show coverage. For each framework
    key the rows use, this returns Key, Name, Version, Url, Complete and Requirements.

    - A framework that ships with Maester (Get-MtBuiltInFramework) lists every requirement with its facts
      (Level, Profile, Criticality, Strategy, Guideline, Section and so on), without Related and Tests. A
      catalogue larger than -MaxRequirements (the ISM) lists only the requirements the rows name, and
      Complete is $false.
    - A framework that a custom suite or a Maester Pack declares, and that discovery read in this run
      (Get-MtDiscoveredFramework), is listed the same way, after the shipped ones. A shipped framework and the
      NIST catalogue keep their keys: a custom framework with one of those keys is not listed. If separate
      discovery calls in one process select different valid files for one key, neither is listed for the rest
      of that process (Register-MtDiscoveredFramework warns). One inventory scan keeps the first declaration
      (Get-MtFrameworkIndex). Merging the partitions of a run keeps the entries the partitions carry, in place
      of any the merging session discovered (Merge-MtPartitionResult), without detecting conflicts between
      files that different partitions loaded.
    - NIST SP 800-53 (assets/MaesterNistControls.json) lists only the controls and statements the rows name.
      A statement keeps its own Id and carries the ParentId, Title and Family of the control or enhancement.
      Complete is $false: a run is never meant to cover the whole catalogue.
    - A framework key that none of these knows has no entry.

    Frameworks are listed in the order Maester ships them, then those of custom suites and packs by key, then NIST.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Result rows with Benchmark and Control.
        [Parameter()] [AllowNull()] [AllowEmptyCollection()] [object[]] $InputObject = @(),

        # The largest catalogue that is listed in full.
        [Parameter()] [int] $MaxRequirements = 300
    )

    $ignoreCase = [System.StringComparer]::OrdinalIgnoreCase
    # Framework key to the requirement IDs the rows name.
    $used = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.HashSet[string]]]::new($ignoreCase)
    $add = {
        param($key, $id)
        if (-not $key -or -not $id) { return }
        if (-not $used.ContainsKey($key)) { $used[$key] = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal) }
        $null = $used[$key].Add($id)
    }
    foreach ($row in $InputObject) {
        if ($null -eq $row) { continue }
        if ($row.PSObject.Properties['Benchmark'] -and $row.Benchmark -and $row.Benchmark.Framework) {
            & $add ([string]$row.Benchmark.Framework) ([string]$row.Benchmark.Requirement)
        }
        if ($row.PSObject.Properties['Control']) {
            foreach ($reference in @($row.Control | Where-Object { $_ })) {
                $key, $id = ([string]$reference) -split ':', 2
                & $add $key $id
            }
        }
    }
    if ($used.Count -eq 0) { return }

    # One entry per framework: its catalogue, or only the requirements the rows name when it is too large.
    $describe = {
        param($framework, $max)
        $complete = @($framework.Requirements).Count -le $max
        $requirements = @(foreach ($requirement in $framework.Requirements) {
                if (-not $complete -and -not $used[$framework.Key].Contains([string]$requirement.Id)) { continue }
                $entry = [ordered]@{ Id = [string]$requirement.Id }
                foreach ($fact in $requirement.PSObject.Properties) {
                    if ($fact.Name -in 'Id', 'Related', 'Tests') { continue }
                    $entry[$fact.Name] = $fact.Value
                }
                [pscustomobject]$entry
            })
        [pscustomobject][ordered]@{
            Key          = $framework.Key
            Name         = $framework.Name
            Version      = $framework.Version
            Url          = $framework.Url
            Complete     = $complete
            Requirements = $requirements
        }
    }

    $nistKey = 'nist-800-53-r5'
    $listed = [System.Collections.Generic.HashSet[string]]::new($ignoreCase)
    foreach ($framework in @(Get-MtBuiltInFramework)) {
        if (-not $framework.IsValid -or -not $used.ContainsKey($framework.Key)) { continue }
        $null = $listed.Add($framework.Key)
        & $describe $framework $MaxRequirements
    }

    # A custom or pack framework cannot take the key of a shipped one, nor that of the pinned NIST catalogue.
    # Keys sort in the invariant culture, so the order is the same on every machine (in da-DK, 'aa' sorts after 'z').
    foreach ($framework in @(Get-MtDiscoveredFramework | Sort-Object -Property Key -Culture 'iv')) {
        if (-not $framework.IsValid -or -not $used.ContainsKey($framework.Key) -or $listed.Contains($framework.Key)) { continue }
        if ([string]::Equals($framework.Key, $nistKey, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        $null = $listed.Add($framework.Key)
        & $describe $framework $MaxRequirements
    }

    if ($used.ContainsKey($nistKey)) {
        $nist = Get-MtNistControlCatalog
        if ($nist) {
            # CISA SCuBA's Related values also name statements. The pinned catalogue stops at controls
            # and enhancements, so only accept these references, never an arbitrary suffix on a known ID.
            $statements = @{
                'AC-2'     = 'AC-2d'
                'AC-17'    = 'AC-17a'
                'AC-19'    = 'AC-19a'
                'AC-20'    = 'AC-20b'
                'AC-21'    = 'AC-21a', 'AC-21b'
                'AT-2'     = 'AT-2b'
                'AU-12'    = 'AU-12c'
                'CM-7'     = 'CM-7b'
                'IA-5'     = 'IA-5c', 'IA-5g'
                'SC-7(10)' = 'SC-7(10)(a)'
                'SC-15'    = 'SC-15a'
            }
            [pscustomobject][ordered]@{
                Key          = $nistKey
                Name         = [string]$nist.Name
                Version      = [string]$nist.Version
                Url          = 'https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final'
                Complete     = $false
                Requirements = @(foreach ($control in $nist.Controls) {
                        if ($used[$nistKey].Contains([string]$control.Id)) { [pscustomobject][ordered]@{ Id = [string]$control.Id; Title = $control.Title; Family = $control.Family } }
                        foreach ($statement in $statements[$control.Id]) {
                            if ($used[$nistKey].Contains($statement)) {
                                [pscustomobject][ordered]@{ Id = $statement; ParentId = $control.Id; Title = $control.Title; Family = $control.Family }
                            }
                        }
                    })
            }
        }
    }
}
