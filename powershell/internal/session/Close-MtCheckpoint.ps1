function Close-MtCheckpoint {
    <#
    .SYNOPSIS
    Internal: Closes the checkpoint of a run or a backup, and deletes it when the run got to its end.

    .EXAMPLE
    Close-MtCheckpoint -Checkpoint $checkpoint -Remove

    Closes and deletes the file: the run is complete and there is nothing to continue.
    #>
    [CmdletBinding()]
    param(
        # From Open-MtCheckpoint. Nothing happens without one.
        [Parameter()]
        [AllowNull()]
        [hashtable] $Checkpoint,

        # Delete the file.
        [Parameter()]
        [switch] $Remove
    )

    if (-not $Checkpoint) { return }
    $Checkpoint.Stream.Dispose()
    if (-not $Remove) { return }
    try {
        [System.IO.File]::Delete($Checkpoint.Path)
    } catch {
        Write-Warning "The run is complete, but '$($Checkpoint.Path)' could not be deleted: $($_.Exception.Message) Delete it before the next run, or that run continues from it."
    }
}
