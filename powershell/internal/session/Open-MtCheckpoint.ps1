function Open-MtCheckpoint {
    <#
    .SYNOPSIS
    Internal: Opens the checkpoint file of a run or a backup, and reads the finished steps it holds.

    .DESCRIPTION
    A checkpoint is a file of JSON lines. The first line says what it belongs to (its kind, a fingerprint and when the
    run started), and each other line is one finished step (Add-MtCheckpointItem) or a time the run was continued.
    Every line is written whole and flushed, so a process that stops at any point loses at most the step it was in:
    a last line without its end is ignored.

    The steps are used only when the kind and the fingerprint match and the run started less than 24 hours ago. In
    every other case the file is started again, empty, and Reason says why.

    A file that is not a checkpoint is left as it is, and the command fails.

    The file stays open, and locked for every other process, until Close-MtCheckpoint.

    .EXAMPLE
    $checkpoint = Open-MtCheckpoint -Path ./backup.checkpoint -Kind backup -Fingerprint $fingerprint

    Opens the checkpoint of a backup. $checkpoint.Items has the finished steps by ID.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The full path of the file. It is created, with its folder, when it does not exist.
        [Parameter(Mandatory)]
        [string] $Path,

        # What the steps are: run (tests) or backup (types).
        [Parameter(Mandatory)]
        [ValidateSet('run', 'backup')]
        [string] $Kind,

        # From Get-MtCheckpointFingerprint. The steps of a run with another fingerprint are not used.
        [Parameter(Mandatory)]
        [string] $Fingerprint,

        # How long after its start a run can be continued.
        [Parameter()]
        [timespan] $MaximumAge = [timespan]::FromHours(24)
    )

    $invariant = [cultureinfo]::InvariantCulture
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $now = [datetime]::UtcNow
    $folder = [System.IO.Path]::GetDirectoryName($Path)
    if ($folder) { $null = [System.IO.Directory]::CreateDirectory($folder) }
    # The file holds results of the tenant: on macOS and Linux only its owner can read it.
    $options = [System.IO.FileStreamOptions]@{ Mode = 'OpenOrCreate'; Access = 'ReadWrite'; Share = 'None' }
    if (-not $IsWindows) { $options.UnixCreateMode = [System.IO.UnixFileMode]'UserRead, UserWrite' }
    $stream = [System.IO.FileStream]::new($Path, $options)
    # The mode above is for a new file only. A file that was there gets it before anything is written to it.
    $restrict = { if (-not $IsWindows) { [System.IO.File]::SetUnixFileMode($stream.SafeFileHandle, $options.UnixCreateMode) } }

    $checkpoint = @{
        Path = $Path; Stream = $stream; Kind = $Kind; StartedAt = $now; ContinuedAt = [System.Collections.Generic.List[string]]::new()
        Items = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
        Continued = $false; Reason = $null; Failed = $false
        # What the test that is running recorded beside its result (Save-MtRunCheckpointRow).
        Facts = [System.Collections.Generic.List[object]]::new()
        Attachments = [System.Collections.Generic.List[object]]::new()
    }
    try {
        if ($stream.Length -gt 0) {
            $complete = $true
            $reader = [System.IO.StreamReader]::new($stream, $utf8, $false, 65536, $true)
            try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
            # Only a file that Maester wrote is ever emptied: a mistyped path must not cost the user another file.
            if ($text -cnotmatch '\A\{"v":\d+,"kind":"[a-z]+","fingerprint":"') { throw 'The file exists and is not a checkpoint. Choose another path.' }
            & $restrict
            $lines = $text.Split("`n")
            # The text after the last line feed is empty, or a line that was being written when the process stopped.
            if ($lines[-1]) { $complete = $false }
            $text = $null

            $header = $null
            try { $header = if ($lines.Count -gt 1) { ConvertFrom-Json -InputObject $lines[0] -ErrorAction Stop } } catch { Write-Verbose "The first line of $Path is not valid." }
            # ConvertFrom-Json gives a date as a DateTime, in UTC because the text ends in Z.
            $startedAt = if ($header -and $header.startedAt -is [datetime]) { $header.startedAt.ToUniversalTime() } else { $null }
            $checkpoint.Reason = if (-not $header -or $header.v -ne 1 -or $null -eq $startedAt) { 'the file is not a checkpoint this version can read' }
            elseif ([string]$header.kind -ne $Kind) { "it belongs to a $($header.kind)" }
            elseif ([string]$header.fingerprint -cne $Fingerprint) { 'the options, the account, the tenant or the version of Maester changed' }
            elseif ($startedAt -gt $now.AddMinutes(5) -or ($now - $startedAt) -gt $MaximumAge) { "it started more than $([int]$MaximumAge.TotalHours) hours ago" }

            if (-not $checkpoint.Reason) {
                for ($i = 1; $i -lt $lines.Count - 1; $i++) {
                    if (-not $lines[$i]) { continue }
                    try {
                        $line = ConvertFrom-Json -InputObject $lines[$i] -ErrorAction Stop
                        if ($line.continuedAt) { $checkpoint.ContinuedAt.Add(([datetime]$line.continuedAt).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)); continue }
                        $checkpoint.Items[[string]$line.id] = [System.Management.Automation.PSSerializer]::Deserialize([string]$line.value)
                    } catch {
                        Write-Verbose "Line $($i + 1) of $Path is not valid, so its step runs again."
                    }
                }
                $checkpoint.StartedAt = $startedAt
                $checkpoint.Continued = $checkpoint.Items.Count -gt 0
                $null = $stream.Seek(0, [System.IO.SeekOrigin]::End)
                if (-not $complete) { $stream.WriteByte(10) }
                if ($checkpoint.Continued) {
                    $at = $now.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
                    $checkpoint.ContinuedAt.Add($at)
                    Write-MtCheckpointLine -Checkpoint $checkpoint -Value ([ordered]@{ continuedAt = $at })
                }
                return $checkpoint
            }
        }
        & $restrict
        Reset-MtCheckpoint -Checkpoint $checkpoint -Fingerprint $Fingerprint
        return $checkpoint
    } catch {
        $stream.Dispose()
        throw
    }
}
