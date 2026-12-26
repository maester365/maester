function Update-MtBackupView {
    <#
    .SYNOPSIS
    Internal: Updates the console view of Backup-MtTenant: the step of the type, its total, the pages read, the object written.

    .DESCRIPTION
    Backup-MtTenant and Read-MtBackupType call this as they go: the phase of the type (count, delta, changes, list,
    children, reread, write, snapshot), its total when one is known, the objects read so far from the pages of a list
    (Invoke-MtGraphRequest calls it for each page, with @odata.count when Graph sent one), and each object written,
    by name. The state is updated on every call; the console is drawn at most ten times a second (or with -Force), so
    a large data set does not slow down for its display. In the Stream form a progress line is written every ten
    seconds. Sends the backup.type.progress run event at most once a second.

    Does nothing without a view (Start-MtBackupView).

    .EXAMPLE
    Update-MtBackupView -Phase write -Total 1200

    Shows that the 1,200 objects of the type are being written.

    .EXAMPLE
    Update-MtBackupView -Name 'Adele Vance'

    Counts one object written, and shows its name.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates the console display only.')]
    [CmdletBinding()]
    param(
        # The step of the type: count, delta, changes, list, children, reread, write or snapshot.
        [Parameter()]
        [ValidateSet('count', 'delta', 'changes', 'list', 'children', 'reread', 'write', 'snapshot')]
        [string] $Phase,

        # What the step is on, such as the property of a child read (members).
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Detail,

        # The objects (or, for an incremental read, the changes) of the type.
        [Parameter()]
        [AllowNull()]
        [object] $Total,

        # What the total counts: objects, or changes for an incremental read.
        [Parameter()]
        [ValidateSet('objects', 'changes')]
        [string] $TotalKind,

        # The objects read so far from the pages of a list (only while a list, a delta query or its changes are read).
        [Parameter()]
        [AllowNull()]
        [object] $Read,

        # The @odata.count of the first page of the list, when Graph sent one.
        [Parameter()]
        [AllowNull()]
        [object] $ReadTotal,

        # An object was written: its name.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Name,

        # An incremental read: the changes the delta query returned, shown when the type is done.
        [Parameter()]
        [object] $Changes,

        # The incremental read failed and the type is read in full: drop what the incremental attempt set.
        [Parameter()]
        [switch] $FullRead,

        # Draw now.
        [Parameter()]
        [switch] $Force
    )

    $state = $script:__MtBackupView
    if (-not $state) { return }
    $current = $state.Current
    if ($current) {
        if ($FullRead) {
            $current.ReadKind = 'full'; $current.From = $null; $current.Total = $null; $current.TotalKind = 'objects'; $current.Changes = $null
            $Force = $true
        }
        if ($PSBoundParameters.ContainsKey('Changes') -and $null -ne $Changes) { $current.Changes = [int]$Changes }
        if ($Phase) {
            if ($Phase -ne $current.Phase) { $current.Read = 0 }
            $current.Phase = $Phase
            $current.Detail = $Detail
            $Force = $true
        } elseif ($PSBoundParameters.ContainsKey('Detail')) { $current.Detail = $Detail }
        if ($PSBoundParameters.ContainsKey('Total') -and $null -ne $Total) { $current.Total = [int]$Total }
        if ($TotalKind) { $current.TotalKind = $TotalKind }
        if ($null -ne $Read -and $current.Phase -in 'list', 'delta', 'changes') {
            $current.Read = [int]$Read
            # The total of a list that Graph counted, when the type had none: not for the changes of a delta query.
            if ($null -ne $ReadTotal -and "$ReadTotal" -ne '' -and $null -eq $current.Total -and $current.Phase -eq 'list') {
                $count = 0
                if ([int]::TryParse("$ReadTotal", [ref]$count)) { $current.Total = $count }
            }
        }
        if ($PSBoundParameters.ContainsKey('Name')) {
            $current.Done++
            $current.Name = $Name
        }
    }
    if ($state.Mode -eq 'None' -and -not $__MtSession.RunEvents) { return }

    # At most ten frames a second, and an event a second.
    if (-not $Force -and $state.LastDraw -and $state.LastDraw.ElapsedMilliseconds -lt 100) { return }
    if ($state.LastDraw) { $state.LastDraw.Restart() } else { $state.LastDraw = [System.Diagnostics.Stopwatch]::StartNew() }

    $inv = [cultureinfo]::InvariantCulture
    $n = { param($value) ([int64]$value).ToString('N0', $inv) }
    $u = $state.Unicode
    $dot = if ($u) { ' · ' } else { ', ' }
    $ellipsis = if ($u) { '…' } else { '...' }

    if ($current -and $__MtSession.RunEvents -and ($Force -or -not $state.LastEvent -or $state.LastEvent.ElapsedMilliseconds -ge 1000)) {
        if ($state.LastEvent) { $state.LastEvent.Restart() } else { $state.LastEvent = [System.Diagnostics.Stopwatch]::StartNew() }
        $counter = $current.Counter
        Send-MtRunEvent 'backup.type.progress' ([ordered]@{
                backupType = $current.Type; phase = $current.Phase; fetched = $current.Read; done = $current.Done; total = $current.Total; totalKind = $current.TotalKind
                name = $current.Name
                added = if ($counter) { $counter.Added } else { 0 }; changed = if ($counter) { $counter.Changed } else { 0 }; unchanged = if ($counter) { $counter.Unchanged } else { 0 }
            })
    }

    # What the type is doing now, in words.
    $phaseText = $null
    $progressText = $null
    if ($current) {
        $kind = if ($current.TotalKind -eq 'changes') { 'changes' } else { 'objects' }
        $phaseText = switch ($current.Phase) {
            'count' { "Counting the $kind" }
            'delta' { "Reading the delta query$(if ($current.Detail) { " ($($current.Detail))" })" }
            'changes' { 'Reading the changes since the last snapshot' }
            'list' { 'Reading from Microsoft Graph' }
            'children' { "Reading the $($current.Detail)" }
            'reread' { "Reading the $($current.Detail) changed objects again" }
            'write' { if ($current.Name) { $current.Name } else { 'Writing' } }
            'snapshot' { 'Writing the manifest' }
            default { 'Starting' }
        }
        if ($current.Phase -in 'list', 'delta', 'changes' -and $current.Read -gt 0) {
            $progressText = if ($current.Total -and $current.Phase -eq 'list') { "$(& $n $current.Read) of $(& $n $current.Total) read" } else { "$(& $n $current.Read) read" }
        } elseif ($current.Phase -eq 'write') {
            $progressText = if ($null -ne $current.Total) { "$(& $n $current.Done) / $(& $n $current.Total) $kind" } else { "$(& $n $current.Done) $kind" }
        } elseif ($null -ne $current.Total) {
            $progressText = "$(& $n $current.Total) $kind"
        }
    }
    # The changes of the type so far.
    $changeText = $null
    if ($current -and $current.Counter) {
        $counter = $current.Counter
        $changeText = if ($counter.Compared) {
            "+$(& $n $counter.Added) added$dot$(& $n $counter.Changed) changed$dot$(& $n $counter.Unchanged) unchanged"
        } else { "Not compared: $($counter.Reason)" }
    }
    # The run so far.
    $overall = "Types $(& $n $state.TypesDone) / $(& $n $state.TypesTotal)$dot$(& $n $state.Objects) objects$dot$(& $n $state.NewFiles) new files"
    if ($state.ComparedTypes -gt 0) { $overall += "$dot+$(& $n $state.Added) ~$(& $n $state.Changed) -$(& $n $state.Removed)" }
    $overall += "$dot$(& $n $state.Gaps) gap$(if ($state.Gaps -ne 1) { 's' })$dot$(Format-MtDuration $state.Clock.Elapsed)"

    switch ($state.Mode) {
        'Dashboard' {
            $renderer = $state.Renderer
            try {
                if ($current) {
                    $stage = $current.Label
                    if ($current.ReadKind -eq 'incremental') { $stage += $dot + 'changes only' }
                    $writing = $current.Phase -eq 'write'
                    $progress = [Maester.Engine.MtOutputProgress]@{
                        Stage       = $stage
                        StageNumber = $current.Index
                        StageCount  = $state.TypesTotal
                        Completed   = if ($writing) { $current.Done } elseif ($current.Phase -eq 'list') { $current.Read } else { 0 }
                        Total       = if ($null -ne $current.Total -and ($writing -or $current.Phase -eq 'list')) { [int]$current.Total } else { 0 }
                        Current     = [string[]]@($(if ($writing -or -not $progressText) { $phaseText } else { "$phaseText$ellipsis $progressText" }))
                        Status      = [string]$changeText
                    }
                    $renderer.SetOutputProgress($progress)
                } else {
                    $renderer.SetOutputProgress($null)
                }
                $renderer.WriteOutput($overall, $true)
                if ($state.OwnsRenderer) {
                    $lines = [System.Collections.Generic.List[string]]::new()
                    $c = $state.Console
                    if ($state.ComparedTypes -gt 0 -or ($current -and $current.Counter -and $current.Counter.Compared)) {
                        $lines.Add((Format-MtConsoleText "+ $(& $n $state.Added) added" -Style Passed -Console $c))
                        $lines.Add((Format-MtConsoleText "~ $(& $n $state.Changed) changed" -Style Error -Console $c))
                        $lines.Add((Format-MtConsoleText "- $(& $n $state.Removed) removed" -Style Failed -Console $c))
                        $lines.Add((Format-MtConsoleText "= $(& $n $state.Unchanged) unchanged" -Style Dim -Console $c))
                    } else {
                        $lines.Add((Format-MtConsoleText 'Nothing to compare with yet' -Style Dim -Console $c))
                    }
                    if ($state.Gaps -gt 0) {
                        $reasons = @(foreach ($key in $state.GapReasons.Keys) { "$(& $n $state.GapReasons[$key]) $key" }) -join ', '
                        $lines.Add((Format-MtConsoleText "Gaps: $reasons" -Style Error -Console $c))
                    } else {
                        $lines.Add((Format-MtConsoleText 'No gaps' -Style Dim -Console $c))
                    }
                    $renderer.SetPanelText('Changes', 'Changes', [string[]]$lines)
                }
            } catch {
                Write-Debug "Backup view: the dashboard could not be updated: $_"
            }
        }
        'Compact' {
            $parts = @("Backup $(& $n ($state.TypesDone + [int][bool]$current)) / $(& $n $state.TypesTotal)")
            if ($current) { $parts += $current.Label; if ($progressText) { $parts += $progressText }; if ($phaseText) { $parts += $phaseText } }
            try { $state.Renderer.ShowStatus(($parts -join $dot)) } catch { Write-Debug "Backup view: the status line could not be drawn: $_" }
        }
        'Stream' {
            if ($state.LastBeat.Elapsed.TotalSeconds -ge 10) {
                $state.LastBeat.Restart()
                $line = "[Maester Backup] $overall"
                if ($current) { $line += "$dot$($current.Type)$(if ($progressText) { " ($progressText)" })" }
                Write-MtConsoleLine (Format-MtConsoleText $line -Style Dim -Console $state.Console)
            }
        }
    }
}
