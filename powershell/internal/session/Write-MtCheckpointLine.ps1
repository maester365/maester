function Write-MtCheckpointLine {
    <#
    .SYNOPSIS
    Internal: Writes one line to an open checkpoint and flushes it to the file.

    .EXAMPLE
    Write-MtCheckpointLine -Checkpoint $checkpoint -Value @{ continuedAt = '2026-12-28T10:00:00Z' }

    Adds the line.
    #>
    [CmdletBinding()]
    param(
        # From Open-MtCheckpoint.
        [Parameter(Mandatory)]
        [hashtable] $Checkpoint,

        # The fields of the line.
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $Value
    )

    $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $Value -Depth 3 -Compress) + "`n")
    $Checkpoint.Stream.Write($bytes, 0, $bytes.Length)
    $Checkpoint.Stream.Flush()
}
