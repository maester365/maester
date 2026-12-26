function Complete-MtBackupViewType {
    <#
    .SYNOPSIS
    Internal: Tells the console view of Backup-MtTenant that the current type is done, and how it went.

    .DESCRIPTION
    Adds the type's objects, new files, changes and gaps to the totals of the run and writes its line: in the
    dashboard every type gets one in the output box; in the compact and Stream forms only a type worth a line does
    (a large data set, a type with a gap, or one with changes since the last snapshot), so a run of hundreds of
    configuration types writes a few lines. Sends the backup.type.finished run event. Does nothing without a view.

    .EXAMPLE
    Complete-MtBackupViewType -Status complete -Objects 12 -NewFiles 2 -Gaps @()

    Ends the current type: complete, with 12 objects, of which 2 were new files.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates the console display only.')]
    [CmdletBinding()]
    param(
        # The status of the type: complete, partial, failed, forbidden or notLicensed.
        [Parameter(Mandatory)]
        [string] $Status,

        # The objects of the type in the snapshot.
        [Parameter()]
        [int] $Objects,

        # The objects whose file the store did not have yet.
        [Parameter()]
        [int] $NewFiles,

        # The gaps of the type (type, key, reason, detail).
        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $Gaps
    )

    $state = $script:__MtBackupView
    if (-not $state -or -not $state.Current) { return }
    $current = $state.Current
    $counter = $current.Counter
    $gapList = @($Gaps | Where-Object { $null -ne $_ })
    $seconds = $current.Clock.Elapsed.TotalSeconds

    $state.TypesDone++
    $state.Objects += $Objects
    $state.NewFiles += $NewFiles
    if ($counter -and $counter.Compared) {
        $state.ComparedTypes++
        $state.Added += $counter.Added
        $state.Changed += $counter.Changed
        $state.Removed += $counter.Removed
        $state.Unchanged += $counter.Unchanged
    }
    foreach ($gap in $gapList) {
        $state.Gaps++
        $reason = [string]$gap.reason
        $state.GapReasons[$reason] = 1 + [int]$state.GapReasons[$reason]
    }

    if ($__MtSession.RunEvents) {
        Send-MtRunEvent 'backup.type.finished' ([ordered]@{
                backupType = $current.Type; status = $Status; read = $current.ReadKind; objects = $Objects; newFiles = $NewFiles
                compared = [bool]($counter -and $counter.Compared)
                added = if ($counter) { $counter.Added } else { 0 }; changed = if ($counter) { $counter.Changed } else { 0 }
                removed = if ($counter) { $counter.Removed } else { 0 }; unchanged = if ($counter) { $counter.Unchanged } else { 0 }
                gaps = $gapList.Count; seconds = [math]::Round($seconds, 3)
            })
    }

    if ($state.Mode -ne 'None') {
        $c = $state.Console
        $u = $state.Unicode
        $inv = [cultureinfo]::InvariantCulture
        $n = { param($value) ([int64]$value).ToString('N0', $inv) }
        $changes = $counter -and $counter.Compared -and ($counter.Added + $counter.Changed + $counter.Removed) -gt 0
        $mark, $style = switch ($Status) {
            'complete' { $(if ($u) { '✓' } else { '+' }), 'Passed' }
            'partial' { '!', 'Error' }
            'notLicensed' { $(if ($u) { '–' } else { '-' }), 'Dim' }
            default { $(if ($u) { '✗' } else { 'x' }), 'Failed' }
        }
        $text = "$($current.Label)  $(& $n $Objects) object$(if ($Objects -ne 1) { 's' })"
        if ($current.ReadKind -eq 'incremental' -and $null -ne $current.Changes) { $text += " ($(& $n $current.Changes) changed since the last snapshot)" }
        if ($changes) { $text += "  +$(& $n $counter.Added) ~$(& $n $counter.Changed) -$(& $n $counter.Removed)" }
        if ($Status -ne 'complete') {
            $first = @($gapList | Select-Object -First 1)
            # notLicensed says it all; for the rest the first line of the reason, short enough for one line of the log.
            $why = if ($first -and $Status -ne 'notLicensed') { ConvertTo-MtConsoleSafeText -Text (([string]$first.detail -split "`r?`n")[0]) -Console $c } else { '' }
            if ($why.Length -gt 60) { $why = $why.Substring(0, 57) + '...' }
            $text += "  $Status$(if ($gapList.Count -gt 1) { " ($($gapList.Count) gaps)" })$(if ($why) { ": $why" })"
        }
        $text += "  $(Format-MtDuration ([timespan]::FromSeconds($seconds)))"
        $worthALine = $current.Large -or $gapList.Count -gt 0 -or $Status -ne 'complete' -or $changes
        if ($state.Mode -eq 'Dashboard') {
            try { $state.Renderer.WriteOutput("$mark $text") } catch { Write-Debug "Backup view: the line could not be added: $_" }
        } elseif ($worthALine) {
            Write-MtConsoleLine "   $(Format-MtConsoleText $mark -Style $style -Console $c) $(Format-MtConsoleText $text -Style $(if ($style -eq 'Passed') { 'Dim' } else { $style }) -Console $c)"
        }
    }
    $state.Current = $null
    Update-MtBackupView -Force
}
