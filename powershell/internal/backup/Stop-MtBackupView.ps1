function Stop-MtBackupView {
    <#
    .SYNOPSIS
    Internal: Ends the console view of Backup-MtTenant: gives the screen back, then writes the summary.

    .DESCRIPTION
    Sends the backup.finished run event (with the summary's counts, or completed false for a run that did not get to
    its end). A dashboard the view opened itself is closed (Stop-MtConsoleOutput), with the warnings and errors that
    were kept while it had the screen written after it; then the summary is written (Write-MtBackupSummary), unless the
    view is embedded in Invoke-Maester, which writes it under the summary of the tests, or there is no summary (the run
    failed or was stopped). Safe to call when there is no view, and more than once.

    .EXAMPLE
    Stop-MtBackupView -Snapshot $summary

    Ends the view and writes the summary of the backup.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Restores the console only.')]
    [CmdletBinding()]
    param(
        # The summary Backup-MtTenant returns, or $null for a run that did not finish.
        [Parameter()]
        [AllowNull()]
        [object] $Snapshot,

        # Warning and error records kept while the dashboard had the screen.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $Message
    )

    $state = $script:__MtBackupView
    if (-not $state) { return }
    $script:__MtBackupView = $null

    if ($__MtSession.RunEvents) {
        $data = [ordered]@{ completed = $null -ne $Snapshot; seconds = [math]::Round($state.Clock.Elapsed.TotalSeconds, 3) }
        if ($Snapshot) {
            $data.snapshotId = [string]$Snapshot.SnapshotId; $data.status = [string]$Snapshot.Status; $data.types = [int]$Snapshot.Types
            $data.objects = [int]$Snapshot.Objects; $data.newFiles = [int]$Snapshot.NewFiles; $data.comparedTypes = [int]$Snapshot.ComparedTypes
            $data.added = [int]$Snapshot.Added; $data.changed = [int]$Snapshot.Changed; $data.removed = [int]$Snapshot.Removed; $data.unchanged = [int]$Snapshot.Unchanged
            $data.gaps = @($Snapshot.Gaps | Where-Object { $_ }).Count
        }
        Send-MtRunEvent 'backup.finished' $data
    }

    try {
        switch ($state.Mode) {
            'Dashboard' {
                if ($state.OwnsRenderer) {
                    if ($Snapshot) { try { $state.Renderer.StartPhase('Snapshot') } catch { Write-Debug "Backup view: $_" } }
                    Stop-MtConsoleOutput -Message $Message
                } else {
                    # The run's dashboard stays: the box of the backup closes.
                    try { $state.Renderer.StopOutput() } catch { Write-Debug "Backup view: the output box could not be closed: $_" }
                }
            }
            'Compact' {
                if ($state.OwnsRenderer) { Stop-MtConsoleOutput -Message $Message }
                else { try { $state.Renderer.ShowStatus($null) } catch { Write-Debug "Backup view: the status line could not be erased: $_" } }
            }
            'Stream' {
                if ($state.Console.CI) { Write-MtCIGroup -End -Console $state.Console }
            }
        }
        if ($Snapshot -and $state.View -eq 'Auto' -and $state.Mode -ne 'None') {
            Write-MtBackupSummary -Snapshot $Snapshot -Console $state.Console
        }
    } catch {
        # The snapshot is written: its display must not fail the command.
        Write-Warning "The backup summary could not be written: $($_.Exception.Message)"
    }
}
