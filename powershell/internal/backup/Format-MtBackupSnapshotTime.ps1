function Format-MtBackupSnapshotTime {
    <#
    .SYNOPSIS
    Internal: The time a snapshot was taken, from its id, for the console: 2026-12-26 01:45 UTC.

    .DESCRIPTION
    A snapshot id starts with the second the run started, yyyyMMddTHHmmssZ. Returns $null for an empty or unknown id.

    .EXAMPLE
    Format-MtBackupSnapshotTime -SnapshotId '20261226T014500Z_fa4efa4e-0000-4000-8000-000000000000'

    Returns 2026-12-26 01:45 UTC.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The snapshot id.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $SnapshotId
    )

    if ([string]::IsNullOrEmpty($SnapshotId) -or $SnapshotId.Length -lt 16) { return $null }
    $invariant = [cultureinfo]::InvariantCulture
    $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    $taken = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($SnapshotId.Substring(0, 16), 'yyyyMMddTHHmmssZ', $invariant, $styles, [ref] $taken)) { return $null }
    return $taken.ToString('yyyy-MM-dd HH:mm', $invariant) + ' UTC'
}
