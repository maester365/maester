function Get-MtBackupAuditSource {
    <#
    .SYNOPSIS
    Internal: The audit sources Backup-MtAuditHistory reads, and how their events map to backup catalogue types.

    .DESCRIPTION
    Reads assets/backup/audit-history.json from the module: for each source (entra, intune) where it is read, how far
    back the source keeps events, and the rules that turn an audit event into a change of a catalogue type, with the
    kind of change it can record (full, properties or whoOnly).

    .EXAMPLE
    (Get-MtBackupAuditSource).sources.entra.retentionDays

    Returns 30, the days the Entra audit log keeps events with a P1 or P2 licence.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Another audit-history.json; used by Maester's tests.
        [Parameter()]
        [string] $Path
    )

    if (-not $Path) { $Path = Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/backup/audit-history.json' }
    return Get-Content -LiteralPath $Path -Raw -Encoding utf8 | ConvertFrom-Json -Depth 20
}
