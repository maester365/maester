function Stop-MtBackupServiceRead {
    <#
    .SYNOPSIS
    Internal: Stops the background reads of a backup that are still running (Start-MtBackupServiceRead) and disposes
    their pools.

    .DESCRIPTION
    Called when Backup-MtTenant ends, whether it finished or failed. A read nobody received (a run stopped part way) is
    stopped; its result is dropped.

    .EXAMPLE
    Stop-MtBackupServiceRead -Handle $reads

    Disposes the reads' runspaces.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Disposes the reads this backup started.')]
    [CmdletBinding()]
    [OutputType([void])]
    param(
        # The handle from Start-MtBackupServiceRead.
        [Parameter()]
        [AllowNull()]
        [hashtable] $Handle
    )

    if (-not $Handle) { return }
    foreach ($read in @($Handle.Reads.Values)) {
        try { $read.PowerShell.Stop() } catch { Write-Verbose "Backup: a background read did not stop: $($_.Exception.Message)" }
        $read.PowerShell.Dispose()
    }
    $Handle.Reads.Clear()
    foreach ($signal in $Handle.Events) { $signal.Set() }
    foreach ($pool in $Handle.Pools) { $pool.Dispose() }
    foreach ($signal in $Handle.Events) { $signal.Dispose() }
    $Handle.Pools.Clear()
    $Handle.Events.Clear()
}
