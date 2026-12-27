function Start-MtBackupViewType {
    <#
    .SYNOPSIS
    Internal: Tells the console view of Backup-MtTenant that a type is being backed up.

    .DESCRIPTION
    Sets the type the view shows (its service and name, its place among the types of the run, and whether it is read
    in full or only for its changes) and the counter of its changes (New-MtBackupChangeCounter). Sends the
    backup.type.started run event. Does nothing without a view (Start-MtBackupView).

    .EXAMPLE
    Start-MtBackupViewType -Entry $entry -Index 3 -Read full -Counter $counter

    Shows that the third type of the run is being read in full.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates the console display only.')]
    [CmdletBinding()]
    param(
        # The catalogue entry.
        [Parameter(Mandatory)]
        [object] $Entry,

        # Its place in the run, from 1.
        [Parameter(Mandatory)]
        [int] $Index,

        # full, or incremental (only what changed since an earlier snapshot).
        [Parameter()]
        [ValidateSet('full', 'incremental')]
        [string] $Read = 'full',

        # The snapshot an incremental read continues from.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $From,

        # From New-MtBackupChangeCounter.
        [Parameter()]
        [AllowNull()]
        [hashtable] $Counter
    )

    $state = $script:__MtBackupView
    if (-not $state) { return }
    $typeName = [string]$Entry.type
    $serviceKey = [string]$Entry.service
    $service = Get-MtBackupServiceName -Service $serviceKey
    $name = if ([string]$Entry.displayName) { [string]$Entry.displayName } else { $typeName }
    $dot = if ($state.Unicode) { ' · ' } else { ' - ' }
    $state.Current = @{
        Type      = $typeName
        Service   = $service
        Label     = "$service$dot$name"
        Index     = $Index
        ReadKind  = $Read
        From      = $From
        Large     = [string]$Entry.tier -eq 'directory'
        Phase     = 'start'
        Detail    = $null
        Total     = $null
        Changes   = $null
        TotalKind = if ($Read -eq 'incremental') { 'changes' } else { 'objects' }
        Read      = 0
        Done      = 0
        Name      = $null
        Counter   = $Counter
        Clock     = [System.Diagnostics.Stopwatch]::StartNew()
    }
    if ($__MtSession.RunEvents) {
        Send-MtRunEvent 'backup.type.started' ([ordered]@{
                backupType = $typeName; service = $serviceKey; name = $name; index = $Index; types = $state.TypesTotal; read = $Read; from = $From
            })
    }
    # A large data set takes a while: in the plain forms its start gets a line of its own.
    if ($state.Mode -eq 'Stream' -and $state.Current.Large) {
        $how = if ($Read -eq 'incremental') { 'reading the changes since the last snapshot' } else { 'reading in full' }
        Write-MtConsoleLine (Format-MtConsoleText "   $(if ($state.Unicode) { '›' } else { '>' }) $($state.Current.Label): $how" -Style Dim -Console $state.Console)
    }
    Update-MtBackupView -Force
}
