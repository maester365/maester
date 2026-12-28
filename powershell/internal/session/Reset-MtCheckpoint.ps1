function Reset-MtCheckpoint {
    <#
    .SYNOPSIS
    Internal: Empties a checkpoint, so its run starts from the beginning.

    .EXAMPLE
    Reset-MtCheckpoint -Checkpoint $checkpoint -Fingerprint $fingerprint

    Forgets the finished steps and writes a new first line.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Keeps the progress of a command that the caller already confirmed.')]
    [CmdletBinding()]
    param(
        # From Open-MtCheckpoint.
        [Parameter(Mandatory)]
        [hashtable] $Checkpoint,

        # From Get-MtCheckpointFingerprint.
        [Parameter(Mandatory)]
        [string] $Fingerprint
    )

    $Checkpoint.Items.Clear()
    $Checkpoint.ContinuedAt.Clear()
    $Checkpoint.Continued = $false
    $Checkpoint.StartedAt = [datetime]::UtcNow
    $Checkpoint.Stream.SetLength(0)
    Write-MtCheckpointLine -Checkpoint $Checkpoint -Value ([ordered]@{
            v = 1; kind = $Checkpoint.Kind; fingerprint = $Fingerprint
            startedAt = $Checkpoint.StartedAt.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
        })
}
