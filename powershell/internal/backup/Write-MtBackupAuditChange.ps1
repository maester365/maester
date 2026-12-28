function Write-MtBackupAuditChange {
    <#
    .SYNOPSIS
    Internal: Appends audit changes to a tenant's audit history in the backup store, each change once.

    .DESCRIPTION
    Each change goes in the month file of its time (audit/<tenant>/<yyyy-MM>.jsonl), one compressed JSON object a
    line, in time order within the lines this call adds. A change whose id (source:eventId) the file already holds is
    skipped, so reading an overlapping window again, or a backfill over days already read, adds nothing twice. Returns
    the number of changes written.

    .EXAMPLE
    Write-MtBackupAuditChange -Root $root -TenantId $tenantId -Change $changes

    Appends the changes the store does not have yet and returns how many that was.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([int])]
    param(
        # The full path of the store's root folder.
        [Parameter(Mandatory)]
        [string] $Root,

        # The tenant, a GUID.
        [Parameter(Mandatory)]
        [string] $TenantId,

        # The changes, from ConvertFrom-MtEntraAuditEvent and ConvertFrom-MtIntuneAuditEvent.
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Change
    )

    $folder = Get-MtBackupAuditFolder -Root $Root -TenantId $TenantId
    $written = 0
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $byMonth = $Change | Where-Object { $_ } | Group-Object -Property { ([string]$_.at).Substring(0, 7) }
    foreach ($month in $byMonth) {
        if ($month.Name -notmatch '^\d{4}-\d{2}$') { continue }
        $file = [System.IO.Path]::Combine($folder, $month.Name + '.jsonl')
        $known = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        foreach ($line in @(Read-MtBackupAuditFile -Path $file)) { $null = $known.Add([string]$line.id) }
        $lines = [System.Collections.Generic.List[string]]::new()
        foreach ($item in @($month.Group | Sort-Object -Property { [string]$_.at }, { [string]$_.id })) {
            if (-not $known.Add([string]$item.id)) { continue }
            $lines.Add((ConvertTo-MtBackupAuditLine -Change $item))
        }
        if ($lines.Count -eq 0) { continue }
        if ($PSCmdlet.ShouldProcess($file, "Append $($lines.Count) audit changes")) {
            $null = [System.IO.Directory]::CreateDirectory($folder)
            # A run cut off mid-line leaves a file that doesn't end with a new line: start on a line of its own.
            if ([System.IO.File]::Exists($file)) {
                $stream = [System.IO.File]::OpenRead($file)
                try {
                    if ($stream.Length -gt 0) {
                        $null = $stream.Seek(-1, [System.IO.SeekOrigin]::End)
                        if ($stream.ReadByte() -ne 10) { $lines.Insert(0, '') }
                    }
                } finally {
                    $stream.Dispose()
                }
            }
            [System.IO.File]::AppendAllLines($file, $lines, $utf8)
            $written += @($lines | Where-Object { $_ }).Count
        }
    }
    return $written
}
