function Protect-MtReport {
    <#
    .SYNOPSIS
    Locks a Maester HTML report, and a backup of the tenant's configuration, so that only the consultant who made a share code can open it.

    .DESCRIPTION
    Use this to send a Maester report to a consultant without anyone else being able to read it. The consultant
    makes a share code in Maester Pro (Secure share, Open a report) and sends it to you. This command encrypts
    the report to that code and writes a .maester file, which you send by email, Teams or any other way.
    Only the consultant's Maester Pro opens the file, view-only, until it expires.

    The share code only locks reports. It cannot open one, so the consultant can send it in a normal message.
    Before it locks the report, the command shows who the code is for and its safety number. Read that number
    to the consultant to check that nobody swapped the code on its way to you. The command returns a check
    number, which the consultant sees beside the report. Tell it to them the same way, on a call for example: anyone
    who has the share code can lock a file for them, so a matching check number is what shows that the file came from you.

    Maester Pro stops opening the file when it expires. The expiry is kept by Maester Pro, not by the encryption, so it
    limits how long the consultant can view the report, not what a consultant who wants to keep it could do.

    With -BackupPath, the tenant's configuration goes into the same file, from a Maester Backup store (Backup-MtTenant).
    The consultant browses it in Maester Pro beside the report, and can't restore from it. Users and devices are
    left out unless you ask for them with -UsersAndDevices. Unless you choose Include, the people the backup knows are
    also replaced in every other object: names, sign-in names, email addresses, phone numbers and device names become
    "User 12" or "Device 3". Group addresses and object IDs stay. A name that is not a user's full name, such as a first
    name alone in a policy's description, is not found, so look through your policies if that matters. The report itself
    is locked as it is: run Invoke-Maester with -RedactUserIdentity to leave people's names out of the report.

    To run the tests, take the backup and lock both in one go, use Invoke-Maester -Backup -BackupAll -ShareCode.

    Everything happens on this computer. Nothing is uploaded, and the original report and backup are not changed.

    The report must be an HTML report of one tenant made by Maester 3.0 or later.

    .EXAMPLE
    Protect-MtReport -Path ./test-results/TestResults-2027-01-05-091500.html -ShareCode 'MSHARE1-eyJyZXF1ZXN0...'

    Locks the report to the consultant's code. The file is written next to the report and opens for 30 days.

    .EXAMPLE
    Protect-MtReport -Path ./report.html -ShareCode $code -ExpiresInDays 90 -OutputFolder ./to-send

    Locks the report for 90 days and writes the file to another folder.

    .EXAMPLE
    Protect-MtReport -Path ./report.html -ShareCode $code -BackupPath ./maester-backup

    Locks the report together with the tenant's configuration from its latest backup, without users and devices.

    .EXAMPLE
    Protect-MtReport -Path ./report.html -ShareCode $code -BackupPath ./maester-backup -UsersAndDevices Redact

    Includes users and devices too, with their names and contact details replaced.

    .EXAMPLE
    Protect-MtReport -Path ./report.html -ShareCode $code -Confirm:$false

    Locks the report without asking, for a script. Check the safety number with the consultant once beforehand.

    .LINK
    https://maester.dev/docs/commands/Protect-MtReport
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High', DefaultParameterSetName = 'Report')]
    [OutputType([pscustomobject])]
    param(
        # Path of the Maester HTML report to lock.
        [Parameter(Mandatory, Position = 0, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        # The share code from the consultant. It starts with MSHARE1-. Spaces and line breaks in it are ignored.
        [Parameter(Mandatory, Position = 1)]
        [ValidateNotNullOrEmpty()]
        [string] $ShareCode,

        # How many days the consultant can open the report, from 1 to 90.
        [Parameter()]
        [ValidateRange(1, 90)]
        [int] $ExpiresInDays = 30,

        # Folder for the .maester file. The report's own folder when left out.
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $OutputFolder,

        # Folder of the Maester Backup store to take the tenant's configuration from. Without it, only the report is locked.
        [Parameter(Mandatory, ParameterSetName = 'Backup')]
        [ValidateNotNullOrEmpty()]
        [string] $BackupPath,

        # The backup to include. The latest one of the report's tenant when left out, passing over a backup that left
        # out types which another one has.
        [Parameter(ParameterSetName = 'Backup')]
        [ValidateNotNullOrEmpty()]
        [string] $SnapshotId,

        # What to do with the users and devices in the backup.
        # Exclude (default): leave them out.
        # Redact: include them, with their names and contact details replaced.
        # Include: include the backup as it is, with everyone's names and contact details.
        [Parameter(ParameterSetName = 'Backup')]
        [ValidateSet('Exclude', 'Redact', 'Include')]
        [string] $UsersAndDevices = 'Exclude'
    )

    process {
        # Nothing may be locked after a step that failed.
        $ErrorActionPreference = 'Stop'
        $code = ConvertFrom-MtShareCode -ShareCode $ShareCode

        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            throw "The report '$Path' was not found."
        }
        $reportPath = (Resolve-Path -LiteralPath $Path).ProviderPath
        if (-not $OutputFolder) {
            $folder = [System.IO.Path]::GetDirectoryName($reportPath)
        } elseif (Test-Path -LiteralPath $OutputFolder -PathType Container) {
            $folder = (Resolve-Path -LiteralPath $OutputFolder).ProviderPath
        } else {
            throw "The folder '$OutputFolder' was not found."
        }

        $html = [System.IO.File]::ReadAllText($reportPath)
        $source = Get-MtHtmlReportSource -Html $html

        $backup = $null
        if ($BackupPath) {
            $backup = Get-MtShareBackup -Path $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BackupPath) -TenantId $source.TenantId -SnapshotId $SnapshotId
            if ($UsersAndDevices -ne 'Include' -and $backup.NotAllKnown) {
                Write-Warning ("The backup of $($backup.StartedAt.LocalDateTime.ToString('d MMMM yyyy')) didn't read all of the tenant's $($backup.NotAllKnown -join ' and '). The names of those it doesn't have are not recognised in policies and other objects, and stay readable. " +
                    'To replace them too, take a backup with Backup-MtTenant -All and lock that one.')
            }
        }

        $recipient = if ($code.Email) { "$($code.Name) ($($code.Email))" } else { $code.Name }
        $what = "the report of $($source.TenantName)"
        if ($backup) {
            $people = @{ Exclude = 'without users and devices'; Redact = 'with users and devices redacted'; Include = "with everyone's names and contact details" }[$UsersAndDevices]
            $what += " and the tenant configuration from the backup of $($backup.StartedAt.LocalDateTime.ToString('d MMMM yyyy')), $people,"
        }
        $question = "Lock $what so that only $recipient can open it, for $ExpiresInDays day(s)?`n" +
            "The safety number of this share code is $($code.SafetyNumber). Check with $($code.Name) that theirs is the same."
        if (-not $PSCmdlet.ShouldProcess("Locking $what for $recipient, safety number $($code.SafetyNumber).", $question, 'Lock Maester report')) {
            return
        }

        $configuration = if ($backup) {
            Write-Verbose "Adding snapshot $($backup.SnapshotId) to the file (users and devices: $UsersAndDevices)."
            [Maester.Engine.Backup.Share.MtBackupShare]::ToJson($backup.Store, $backup.SnapshotId, $UsersAndDevices)
        }
        $createdAt = [System.DateTimeOffset]::UtcNow
        $expiresAt = $createdAt.AddDays($ExpiresInDays)
        $locked = ConvertTo-MtShareFile -Code $code -Html $html -Source $source -CreatedAt $createdAt -ExpiresAt $expiresAt -Configuration $configuration

        $invalid = '[<>:"/\\|?*\x00-\x1f]'
        $name = ("$($source.TenantName) report for $($code.Name)" -replace $invalid, ' ' -replace '\s+', ' ').Trim().TrimEnd('.')
        if ($name.Length -gt 100) { $name = $name.Substring(0, 100).TrimEnd() }
        $target = Join-Path $folder "$name.maester"
        # CreateNew never replaces a file, even one that appears between the check and the write.
        for ($number = 2; ; $number++) {
            try {
                $stream = [System.IO.FileStream]::new($target, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
                break
            } catch [System.IO.IOException] {
                if (-not (Test-Path -LiteralPath $target) -or $number -gt 1000) { throw }
                $target = Join-Path $folder "$name ($number).maester"
            }
        }
        try { $stream.Write($locked.Content, 0, $locked.Content.Length) } finally { $stream.Dispose() }

        [pscustomobject]@{
            Path            = $target
            TenantName      = $source.TenantName
            Recipient       = $recipient
            SafetyNumber    = $code.SafetyNumber
            CheckNumber     = $locked.CheckNumber
            ExpiresAt       = $expiresAt.LocalDateTime
            # The backup in the file, and what happened to its users and devices. Null for the report alone.
            SnapshotId      = if ($backup) { $backup.SnapshotId } else { $null }
            UsersAndDevices = if ($backup) { $UsersAndDevices } else { $null }
        }
    }
}
