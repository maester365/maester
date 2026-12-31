function Start-MtBackupView {
    <#
    .SYNOPSIS
    Internal: Starts the console view of a Backup-MtTenant run: the live dashboard on a terminal, plain lines otherwise.

    .DESCRIPTION
    The view is made of the parts Invoke-Maester shows its tests with (Get-MtConsoleMode, Maester.Engine.MtConsoleRenderer,
    Write-MtConsoleLine), in one of three forms:

    - Dashboard: on a terminal (console mode Interactive) large enough for it, the full-screen dashboard of
      Invoke-Maester, with the phases of the backup, the Tenant panel, a Snapshot panel (store, selection, full or
      incremental), a Changes panel (added, changed, removed, unchanged and gaps so far) and the output box: the type
      being backed up, a bar of its objects against the total when there is one, the object being written, the
      changes of the type, and a line for each type that finished. Inside Invoke-Maester -Backup the run's own
      dashboard is used, with the backup in its output box.
    - Compact: on a terminal too small for the dashboard, or with -Verbose, a status line redrawn in place and a line
      for each type worth a line (a large data set, a gap, or changes).
    - Stream: in CI, with redirected output, with MAESTER_OUTPUT_MODE=Stream or Plain, or Invoke-Maester -NonInteractive:
      the same lines for the types, and a progress line every ten seconds. Nothing is redrawn.

    Nothing goes to the success stream. Updates are drawn at most ten times a second (Update-MtBackupView). The view
    is kept in $script:__MtBackupView until Stop-MtBackupView.

    With an Invoke-Maester -OnEvent script block, the view also sends the backup.* run events
    (website/docs/configuration/run-events.md).

    Returns the view state.

    .EXAMPLE
    Start-MtBackupView -TenantId $tenantId -Path $root -Selection 'Config, Users' -Type $selected -SnapshotId $snapshotId

    Starts the view of a backup of the configuration and the users.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates the console display only.')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The tenant being backed up.
        [Parameter(Mandatory)]
        [string] $TenantId,

        # The folder of the backup store.
        [Parameter(Mandatory)]
        [string] $Path,

        # What the run selected, as Format-MtBackupSelection gives it.
        [Parameter()]
        [AllowEmptyString()]
        [string] $Selection,

        # The catalogue entries the run reads, in order.
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Type,

        # How many of them are kept from a backup that was stopped (Backup-MtTenant -CheckpointPath).
        [Parameter()]
        [int] $SavedType,

        # The id of the snapshot the run writes.
        [Parameter()]
        [string] $SnapshotId,

        # How the types with delta queries are read: incremental where an earlier snapshot can be continued, or full (-Full).
        [Parameter()]
        [ValidateSet('incremental', 'full')]
        [string] $Read = 'incremental',

        # The newest earlier snapshot of the tenant in the store, if any.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $PreviousSnapshotId,

        # Auto: the form the console calls for. Embedded: inside Invoke-Maester, which writes the summary itself.
        # None: no view (events only).
        [Parameter()]
        [ValidateSet('Auto', 'Embedded', 'None')]
        [string] $View = 'Auto',

        # The console mode, from Get-MtConsoleMode. Defaults to the session's, then to detection.
        [Parameter()]
        [AllowNull()]
        [pscustomobject] $Console
    )

    if (-not $Console) { $Console = if ($__MtSession -and $__MtSession.Console) { $__MtSession.Console } else { Get-MtConsoleMode } }
    $incrementalTypes = @($Type | Where-Object { $_.source.delta -and $_.source.delta.incremental -eq $true } | ForEach-Object { [string]$_.type })
    $state = @{
        Mode               = 'None'
        View               = $View
        Renderer           = $null
        OwnsRenderer       = $false
        Console            = $Console
        Clock              = [System.Diagnostics.Stopwatch]::StartNew()
        LastDraw           = $null
        LastBeat           = [System.Diagnostics.Stopwatch]::StartNew()
        LastEvent          = $null
        TenantId           = $TenantId
        TenantName         = $null
        Domain             = $null
        Path               = $Path
        Selection          = $Selection
        SnapshotId         = $SnapshotId
        PreviousSnapshotId = $PreviousSnapshotId
        Read               = if ($Read -eq 'full' -or $incrementalTypes.Count -eq 0) { 'full' } else { 'incremental' }
        IncrementalTypes   = [string[]]$incrementalTypes
        TypesTotal         = @($Type).Count
        TypesDone          = 0
        Objects            = 0
        NewFiles           = 0
        Added              = 0
        Changed            = 0
        Removed            = 0
        Unchanged          = 0
        ComparedTypes      = 0
        Gaps               = 0
        GapReasons         = [ordered]@{}
        Current            = $null
        Unicode            = [bool]$Console.Unicode
    }
    $state.ReadText = if ($Read -eq 'full' -and $incrementalTypes.Count -gt 0) { 'full (-Full)' }
    elseif ($incrementalTypes.Count -eq 0) { 'full' }
    else { "incremental where it can ($($incrementalTypes -join ', ')), full for the rest" }
    $script:__MtBackupView = $state

    if ($__MtSession.RunEvents) {
        Send-MtRunEvent 'backup.started' ([ordered]@{
                snapshotId = $SnapshotId; tenantId = $TenantId; path = $Path; selection = $Selection; read = $state.Read; types = $state.TypesTotal; saved = $SavedType
            })
    }
    if ($View -eq 'None') { return $state }

    # The tenant's name for the dashboard or the header of a terminal (one small request, from the session cache when
    # the session already read it). Not inside Invoke-Maester, whose dashboard has it, nor in CI or redirected output.
    if (-not $script:__MtConsoleRenderer -and $Console.Mode -eq 'Interactive') {
        try {
            $organization = @(Invoke-MtGraphRequest -RelativeUri 'organization' -Select 'displayName', 'verifiedDomains' -ErrorAction Stop)[0]
            if ($organization) {
                $state.TenantName = [string]$organization.displayName
                $state.Domain = [string](@($organization.verifiedDomains | Where-Object { $_.isDefault }) | Select-Object -First 1).name
            }
        } catch {
            Write-Debug "Backup view: the tenant's name could not be read: $_"
        }
    }

    $renderer = $script:__MtConsoleRenderer
    if ($renderer) {
        # Inside an Invoke-Maester run: its dashboard or status line shows the backup.
        $state.Renderer = $renderer
        $state.Mode = if ($renderer.IsFullScreen) { 'Dashboard' } else { 'Compact' }
    } elseif ($Console.Mode -eq 'Interactive') {
        # -Verbose and -Debug write lines that would be drawn over: the compact form lets them scroll.
        $fullScreen = $VerbosePreference -notin 'Continue', 'Inquire' -and $DebugPreference -notin 'Continue', 'Inquire'
        $renderer = New-MtConsoleRenderer -Console $Console -FullScreen:$fullScreen
        $state.Renderer = $renderer
        $state.OwnsRenderer = $true
        if ($fullScreen) {
            $banner = Get-MtBanner -Console $Console
            $renderer.SetHeader($(if ($Console.Unicode) { [string[]]$banner.Lines } else { $null }), $banner.Width, $banner.Compact)
            if ($Console.Unicode -and $banner.Tagline.Row -ge 0) {
                $renderer.SetHeaderTagline($banner.Tagline.Row, "$($banner.Tagline.Prefix)", $banner.Tagline.Width, $banner.Tagline.Version, $banner.Tagline.Site, $banner.Tagline.SiteUrl)
            }
            $renderer.SetPhases([string[]]@('Prepare', 'Back up', 'Snapshot'))
            $renderer.SetPanels([string[]]@('Tenant', 'Snapshot', 'Changes', 'Contributor'))
            # The people who wrote, tested and fixed the restore recipes (build/Update-ConsoleContributors.ps1), or the
            # people who built Maester when that list is missing.
            $contributorFile = Join-Path $PSScriptRoot '../../assets/ConsoleBackupContributors.json'
            if (@(Get-MtBackupContributor).Count) {
                $renderer.ContributorTitle = 'Backup contributor'
            } else {
                $contributorFile = Join-Path $PSScriptRoot '../../assets/ConsoleContributors.json'
            }
            if (Test-Path -LiteralPath $contributorFile) { $null = $renderer.LoadContributorsAsync($contributorFile, (Get-Random -Maximum 100000)) }
        }
        $renderer.Open()
        $state.Mode = if ($renderer.IsFullScreen) { 'Dashboard' } else { 'Compact' }
        if ($renderer.IsFullScreen) {
            $renderer.StartPhase('Prepare')
            $account = try { [string](Get-MgContext).Account } catch { '' }
            $renderer.SetTenant($(if ($state.TenantName) { $state.TenantName } else { $TenantId }), [string]$state.Domain, $account)
            # What the snapshot is: the store, what is read and how, and the snapshot it is compared with.
            $previous = Format-MtBackupSnapshotTime -SnapshotId $PreviousSnapshotId
            $renderer.SetPanelText('Snapshot', 'Snapshot', [string[]]@(
                    "Store      $Path"
                    "Selection  $Selection"
                    "Read       $(if ($state.Read -eq 'full') { 'full' } else { 'incremental where it can' })"
                    "Previous   $(if ($previous) { $previous } else { 'none: first backup' })"
                ))
            $renderer.StartPhase('Back up')
        }
    } else {
        $state.Mode = 'Stream'
    }

    if ($state.Mode -eq 'Dashboard') {
        $renderer.StartOutput('Maester Backup')
    } else {
        # The header, as lines: the tenant, the store, what is read and how.
        $c = $Console
        $dot = if ($c.Unicode) { ' · ' } else { ', ' }
        $tenant = (@($state.TenantName, $state.Domain) | Where-Object { $_ } | ForEach-Object { ConvertTo-MtConsoleSafeText ([string]$_) -Console $c }) -join $dot
        if (-not $tenant) { $tenant = $TenantId }
        Write-MtConsoleLine ''
        Write-MtConsoleLine " $(Format-MtConsoleText 'Maester Backup' -Style Bold -Console $c)  $tenant"
        Write-MtConsoleLine (Format-MtConsoleText "   Store      $Path" -Style Dim -Console $c)
        Write-MtConsoleLine (Format-MtConsoleText "   Selection  $Selection ($($state.TypesTotal) type$(if ($state.TypesTotal -ne 1) { 's' }))" -Style Dim -Console $c)
        Write-MtConsoleLine (Format-MtConsoleText "   Read       $($state.ReadText)" -Style Dim -Console $c)
        # The people who made restoring possible, as the dashboard's Backup contributor panel shows them one at a time.
        $people = @(Get-MtBackupContributor | Select-Object -First 5 | ForEach-Object { ConvertTo-MtConsoleSafeText "@$($_.GitHub)" -Console $c })
        if ($people.Count) {
            $all = @(Get-MtBackupContributor).Count
            $more = if ($all -gt $people.Count) { " and $($all - $people.Count) more" } else { '' }
            Write-MtConsoleLine (Format-MtConsoleText "   Thanks to  $($people -join ', ')$more for the restore recipes (maester.dev/contributors)" -Style Dim -Console $c)
        }
        if ($c.CI) { Write-MtCIGroup -Name "Maester Backup: $($state.TypesTotal) types" -Console $c }
    }
    Update-MtBackupView -Force
    return $state
}
