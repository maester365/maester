function Write-MtBackupSummary {
    <#
    .SYNOPSIS
    Internal: Writes the end of a Backup-MtTenant run to the console, in the style of the summary of Invoke-Maester.

    .DESCRIPTION
    A table with one row per service (types, objects, new files, added, changed, removed and gaps), a line of totals
    (types, objects with the new files and the ones the store already had, and the changes since the last snapshot,
    or that this is the first backup), the types read incrementally, the gaps by reason with their types, the
    snapshot id, its manifest and how to see the changes (Compare-MtBackup). -Compact leaves out the table: Invoke-Maester
    -Backup writes it under the summary of the tests.

    Reads only the summary object Backup-MtTenant returns. Writes to the host (Write-MtConsoleLine), never to the
    success stream.

    .EXAMPLE
    Write-MtBackupSummary -Snapshot $summary -Console (Get-MtConsoleMode)

    Writes the summary of the backup.
    #>
    [CmdletBinding()]
    param(
        # The summary Backup-MtTenant returned.
        [Parameter(Mandatory)]
        [object] $Snapshot,

        # From Get-MtConsoleMode.
        [Parameter()]
        [AllowNull()]
        [pscustomobject] $Console,

        # Without the table of services.
        [Parameter()]
        [switch] $Compact
    )

    if (-not $Console) { $Console = if ($__MtSession -and $__MtSession.Console) { $__MtSession.Console } else { Get-MtConsoleMode } }
    $c = $Console
    $u = [bool]$c.Unicode
    $inv = [cultureinfo]::InvariantCulture
    $n = { param($value) ([int64]$value).ToString('N0', $inv) }
    $get = { param($name) if ($Snapshot.PSObject.Properties[$name]) { $Snapshot.$name } else { $null } }
    $dot = if ($u) { ' · ' } else { ', ' }
    $compared = [int](& $get 'ComparedTypes') -gt 0
    $typeResults = @(& $get 'TypeResults' | Where-Object { $_ })
    $gaps = @(& $get 'Gaps' | Where-Object { $_ })

    # Under the summary of the tests (-Compact), which ends with an empty line.
    if (-not $Compact) { Write-MtConsoleLine '' }
    $statusStyle = if ([string]$Snapshot.Status -eq 'complete') { 'Passed' } else { 'Error' }
    Write-MtConsoleLine " $(Format-MtConsoleText 'Maester Backup' -Style Bold -Console $c)$(Format-MtConsoleText $dot -Style Dim -Console $c)$(Format-MtConsoleText ([string]$Snapshot.Status) -Style $statusStyle -Console $c)"

    if (-not $Compact -and $typeResults.Count -gt 0) {
        $rows = @($typeResults | Group-Object Service | ForEach-Object {
                $group = @($_.Group)
                [pscustomobject]@{
                    Name     = [string]$_.Name
                    Types    = $group.Count
                    Objects  = [int](($group | Measure-Object -Property Objects -Sum).Sum)
                    NewFiles = [int](($group | Measure-Object -Property NewFiles -Sum).Sum)
                    Added    = [int](($group | Measure-Object -Property Added -Sum).Sum)
                    Changed  = [int](($group | Measure-Object -Property Changed -Sum).Sum)
                    Removed  = [int](($group | Measure-Object -Property Removed -Sum).Sum)
                    Gaps     = [int](($group | Measure-Object -Property Gaps -Sum).Sum)
                }
            } | Sort-Object @{ Expression = 'Objects'; Descending = $true }, Name)
        $nameWidth = [math]::Max(12, (@($rows | ForEach-Object { $_.Name.Length }) + 7 | Measure-Object -Maximum).Maximum)
        $cell = {
            param($value, $width, $style)
            $text = (& $n $value).PadLeft($width)
            if ([int]$value -gt 0) { Format-MtConsoleText $text -Style $style -Console $c } else { Format-MtConsoleText $text -Style Dim -Console $c }
        }
        $heading = " $('Service'.PadRight($nameWidth))  Types  Objects  New files"
        if ($compared) { $heading += '    Added  Changed  Removed' }
        $heading += '   Gaps'
        Write-MtConsoleLine (Format-MtConsoleText $heading -Style Dim -Console $c)
        foreach ($row in $rows) {
            $line = " $(Format-MtConsoleText $row.Name.PadRight($nameWidth) -Style Bold -Console $c)" + (& $cell $row.Types 7 'Bold') + (& $cell $row.Objects 9 'Bold') + (& $cell $row.NewFiles 11 'Bold')
            if ($compared) { $line += (& $cell $row.Added 9 'Passed') + (& $cell $row.Changed 9 'Error') + (& $cell $row.Removed 9 'Failed') }
            $line += (& $cell $row.Gaps 7 'Error')
            Write-MtConsoleLine $line
        }
        Write-MtConsoleLine (Format-MtConsoleText " $($(if ($u) { '─' } else { '-' }) * ($heading.Length - 1))" -Style Dim -Console $c)
    }

    # Totals.
    $objects = [int](& $get 'Objects')
    $newFiles = & $get 'NewFiles'
    $duration = & $get 'Duration'
    $mark = if ([string]$Snapshot.Status -eq 'complete') { if ($u) { '✓' } else { '+' } } else { '!' }
    $totals = "$(Format-MtConsoleText "$mark $(& $n $Snapshot.Types) types" -Style $statusStyle -Console $c)  $(& $n $objects) objects"
    if ($null -ne $newFiles) { $totals += Format-MtConsoleText " ($(& $n $newFiles) new files, $(& $n ([math]::Max(0, $objects - [int]$newFiles))) already in the store)" -Style Dim -Console $c }
    if ($compared) {
        $parts = @(
            Format-MtConsoleText "+$(& $n (& $get 'Added')) added" -Style $(if ([int](& $get 'Added') -gt 0) { 'Passed' } else { 'Dim' }) -Console $c
            Format-MtConsoleText "~$(& $n (& $get 'Changed')) changed" -Style $(if ([int](& $get 'Changed') -gt 0) { 'Error' } else { 'Dim' }) -Console $c
            Format-MtConsoleText "-$(& $n (& $get 'Removed')) removed" -Style $(if ([int](& $get 'Removed') -gt 0) { 'Failed' } else { 'Dim' }) -Console $c
            Format-MtConsoleText "$(& $n (& $get 'Unchanged')) unchanged" -Style Dim -Console $c
        )
        $totals += "  $($parts -join '  ')"
    }
    if ($duration -is [timespan]) { $totals += "  $(Format-MtConsoleText "($(Format-MtDuration $duration))" -Style Dim -Console $c)" }
    Write-MtConsoleLine " $totals"
    $label = { param($text) Format-MtConsoleText $text.PadRight(12) -Style Bold -Console $c }
    if (-not $compared) {
        Write-MtConsoleLine " $(& $label 'Changes')$(Format-MtConsoleText 'No type had an earlier snapshot to compare with (first backup in this store, another scope, or not read in full).' -Style Dim -Console $c)"
    } elseif ([int](& $get 'ComparedTypes') -lt [int]$Snapshot.Types) {
        $notCompared = [int]$Snapshot.Types - [int](& $get 'ComparedTypes')
        Write-MtConsoleLine " $(& $label 'Changes')$(Format-MtConsoleText "against the last snapshot that read each type; $(& $n $notCompared) type$(if ($notCompared -ne 1) { 's were' } else { ' was' }) not compared (first backup of it, another scope, or not read in full)" -Style Dim -Console $c)"
    }

    $incremental = @(& $get 'Incremental' | Where-Object { $_ })
    if ($incremental.Count -gt 0) {
        $text = @(foreach ($typeName in $incremental) {
                $result = $typeResults | Where-Object { $_.Type -eq $typeName } | Select-Object -First 1
                if ($result -and $null -ne $result.Changes) { "$typeName ($(& $n $result.Changes) change$(if ($result.Changes -ne 1) { 's' }))" } else { $typeName }
            }) -join ', '
        Write-MtConsoleLine " $(& $label 'Incremental')$text"
    }

    if ($gaps.Count -gt 0) {
        $byReason = @($gaps | Group-Object { [string]$_.reason } | Sort-Object Count -Descending)
        $first = $true
        foreach ($group in $byReason) {
            $types = @($group.Group | ForEach-Object { [string]$_.type } | Select-Object -Unique)
            $shown = ($types | Select-Object -First 6) -join ', '
            if ($types.Count -gt 6) { $shown += " and $($types.Count - 6) more" }
            $style = if ($group.Name -eq 'notLicensed') { 'Dim' } else { 'Error' }
            $text = "$(Format-MtConsoleText "$(& $n $group.Count) $($group.Name)" -Style $style -Console $c): $shown"
            Write-MtConsoleLine " $(if ($first) { & $label 'Gaps' } else { ' ' * 12 })$text"
            $first = $false
        }
    }
    Write-MtConsoleLine " $(& $label 'Snapshot')$($Snapshot.SnapshotId)"
    if ($Snapshot.ManifestPath) { Write-MtConsoleLine " $(& $label 'Manifest')$($Snapshot.ManifestPath)" }
    $quoted = "'$(([string]$Snapshot.Path).Replace("'", "''"))'"
    $hint = if ($compared) { "Compare-MtBackup -Path $quoted shows each change" } else { "Get-MtBackupObject -Path $quoted lists what was stored" }
    Write-MtConsoleLine " $(Format-MtConsoleText $hint -Style Dim -Console $c)"
    Write-MtConsoleLine ''
}
