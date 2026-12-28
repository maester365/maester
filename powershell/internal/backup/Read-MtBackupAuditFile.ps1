function Read-MtBackupAuditFile {
    <#
    .SYNOPSIS
    Internal: The audit changes of one month file of a backup store's audit history.

    .DESCRIPTION
    Reads a JSON Lines file (audit/<tenant>/<yyyy-MM>.jsonl). A line that is not JSON, such as one a run that was cut
    off left half written, is skipped with a warning. A missing file holds no changes.

    .EXAMPLE
    Read-MtBackupAuditFile -Path ./maester-backup/audit/<tenant>/2026-12.jsonl

    Returns the changes of December 2026.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The full path of the month file.
        [Parameter(Mandatory)]
        [string] $Path
    )

    if (-not [System.IO.File]::Exists($Path)) { return }
    # Values keep date strings as strings where ConvertFrom-Json can (-DateKind String, PowerShell 7.5 and later).
    $fromJson = @{ Depth = 100; ErrorAction = 'Stop' }
    if ((Get-Command -Name ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $fromJson.DateKind = 'String' }
    foreach ($line in [System.IO.File]::ReadLines($Path)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try {
            ConvertFrom-Json -InputObject $line @fromJson
        } catch {
            Write-Warning "Skipped a line of $Path that is not JSON."
        }
    }
}
