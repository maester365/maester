function Backup-MtAuditHistory {
    <#
    .SYNOPSIS
    Saves who changed the key configuration of the connected tenant, and what they changed, from the tenant's audit
    logs to the backup store.

    .DESCRIPTION
    A snapshot (Backup-MtTenant) shows how the configuration stood when it was taken, not each change made between two
    snapshots, nor who made it. The tenant's audit logs have both, but they are large and kept for a limited time.
    Backup-MtAuditHistory reads only the audit events of a short list of key configuration types, such as Conditional
    Access policies, named locations and Intune compliance and configuration policies, and keeps them next to the
    snapshots, in audit/<tenant id>/ of the backup store, where they are kept as long as the store keeps them.

    It reads two audit sources through Microsoft Graph:

    - The Entra audit log (auditLogs/directoryAudits), kept by Entra for 30 days with Entra ID P1 or P2 and 7 days on
      Entra ID Free. Conditional Access and named location events hold the whole policy before and after the change.
      Needs AuditLog.Read.All and a role that reads the audit log, such as Reports Reader, Security Reader or Global
      Reader.
    - The Intune audit log (deviceManagement/auditEvents), kept by Intune for two years. Events of classic policies,
      such as compliance policies and device configurations, hold each changed property with its old and new value;
      events of settings catalog policies hold who and when only. Needs DeviceManagementApps.Read.All and an Intune
      role with the Audit data permission.

    Each source is asked only for the services and objects on the list (assets/backup/audit-history.json), never for
    the whole log, and each run reads only what was logged since the last run (with 15 minutes of overlap for events
    that arrive late). The first run, and a run with -Backfill, reads as far back as each source keeps events. Every
    change is written once, whatever the overlap.

    Users, groups, apps and devices are left out, because they change every day. Name the ones whose changes matter,
    such as break-glass accounts or the groups Conditional Access policies exclude, with -KeyObject.

    A source the connection cannot read (no permission, no role, no licence) is reported in the summary with its
    status, and never stops the other.

    Get-MtBackupAuditHistory reads the saved changes.

    .EXAMPLE
    Connect-Maester
    Backup-MtAuditHistory -Path ./maester-backup

    Saves the changes to the key configuration types since the last run, or as far back as the audit logs go on the
    first run.

    .EXAMPLE
    Backup-MtAuditHistory -Path ./maester-backup -Backfill

    Reads each audit log as far back as it keeps events again, and adds the changes the store does not have yet.

    .EXAMPLE
    Backup-MtAuditHistory -KeyObject 'fa4efa4e-0000-4000-8000-000000000001', 'fa4efa4e-0000-4000-8000-000000000002'

    Also keeps the changes made to two key objects, such as an emergency access account and an excluded group.

    .EXAMPLE
    Backup-MtTenant -AuditHistory

    Backs up the configuration, then saves the audit history in the same store.

    .LINK
    https://maester.dev/docs/commands/Backup-MtAuditHistory
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        # The folder of the backup store. Defaults to ./maester-backup.
        [Parameter(Position = 0)]
        [string] $Path = './maester-backup',

        # Only these catalogue types, such as entra/conditional-access-policy. Defaults to every type the audit sources
        # map (Get-MtBackupAuditHistory -ListTypes lists them).
        [Parameter()]
        [string[]] $Type,

        # The object ids of users, groups, service principals, apps or devices whose changes are kept too.
        [Parameter()]
        [string[]] $KeyObject,

        # Only these audit sources: entra, intune.
        [Parameter()]
        [ValidateSet('entra', 'intune')]
        [string[]] $Source = @('entra', 'intune'),

        # Read each source as far back as it keeps events, even when an earlier run read it.
        [Parameter()]
        [switch] $Backfill,

        # Another audit-history.json; used by Maester's tests.
        [Parameter(DontShow)]
        [string] $SourcePath
    )

    $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    Write-Verbose "Saving audit history to the backup store at $root."
    $sourceParameters = @{}
    if ($SourcePath) { $sourceParameters.Path = $SourcePath }
    $sources = (Get-MtBackupAuditSource @sourceParameters).sources

    $keyObjects = @($KeyObject | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object {
            $guid = [guid]::Empty
            if (-not [guid]::TryParse($_, [ref] $guid)) { throw "'$_' is not an object id. -KeyObject takes the ids of users, groups, apps or devices." }
            $guid.ToString('D')
        } | Sort-Object -Unique)
    $known = @(Get-MtBackupAuditHistory -ListTypes -SourcePath $SourcePath)
    $types = @($Type | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    foreach ($name in $types) {
        if ($known -notcontains $name) { throw "The audit history does not map the type '$name'. Get-MtBackupAuditHistory -ListTypes lists the types it maps." }
    }

    if (-not $PSCmdlet.ShouldProcess($root, "Save the audit history of $($Source -join ', ') to the backup store")) { return }
    if (-not (Test-MtConnection -Service Graph)) {
        throw "Not connected to Microsoft Graph. Run 'Connect-Maester' first. For more information, use 'Get-Help Connect-Maester'."
    }
    $tenantId = [string](Get-MgContext).TenantId
    if ([string]::IsNullOrEmpty($tenantId)) { throw 'The Microsoft Graph connection does not name a tenant.' }
    $tenantId = $tenantId.ToLowerInvariant()

    # A singleton (a tenant setting such as security defaults) has the key '' in the store, whatever id the audit log gives it.
    $catalogue = @(Get-MtBackupCatalogue)
    $singletons = [System.Collections.Generic.HashSet[string]]::new([string[]]@($catalogue | Where-Object { $_.source.singleton } | ForEach-Object { [string]$_.type }), [System.StringComparer]::Ordinal)
    # The properties a backup redacts, by type: the audit history redacts their old and new values too.
    $redacted = @{}
    foreach ($entry in $catalogue) { $redacted[[string]$entry.type] = [string[]]@($entry.redact | Where-Object { $_ }) }
    $invariant = [cultureinfo]::InvariantCulture
    $startedAt = [datetime]::UtcNow
    $overlap = [timespan]::FromMinutes(15)
    $results = [System.Collections.Generic.List[object]]::new()

    $store = Get-MtBackupStore -Path $root
    $lock = Enter-MtBackupStoreLock -Store $store -TenantId $tenantId
    try {
        $state = Get-MtBackupAuditState -Root $root -TenantId $tenantId
        # Key objects no earlier run followed are read from the start of the retention, like a backfill.
        $followedBefore = @($state.keyObjects | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() })
        $until = $startedAt.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
        # The key objects are recorded as followed only once an Entra read of them has completed (Intune can't read them).
        $entraComplete = $false
        foreach ($name in $Source) {
            $definition = $sources.$name
            $previous = $state.sources.$name
            $farthest = $startedAt.AddDays(-[int]$definition.retentionDays)
            $since = $farthest
            # The checkpoint covers the types the last run read (none listed: every type). A run that reads a type the last one
            # didn't reads from the start of the retention, so the history of that type has no gap.
            $previousTypes = @($previous.types | Where-Object { $_ })
            $widened = $previousTypes.Count -gt 0 -and ($types.Count -eq 0 -or @($types | Where-Object { $previousTypes -notcontains $_ }).Count -gt 0)
            if (-not $Backfill -and -not $widened -and $previous -and $previous.readTo -and $previous.status -eq 'complete') {
                $since = ([datetime]$previous.readTo).ToUniversalTime() - $overlap
                if ($since -lt $farthest) { $since = $farthest }
            }
            # The window ends when this run started, so a response the session cache kept from an earlier run is never taken
            # for a newer read.
            $window = "activityDateTime ge $($since.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)) and activityDateTime le $until"
            $changes = [System.Collections.Generic.List[object]]::new()
            $events = 0
            $status = 'complete'
            $detail = $null
            try {
                if ($name -eq 'entra') {
                    foreach ($service in @($definition.services)) {
                        $serviceTypes = @($service.rules | ForEach-Object { [string]$_.type })
                        if ($types.Count -gt 0 -and -not ($serviceTypes | Where-Object { $types -contains $_ })) { continue }
                        $filter = "loggedByService eq '$([string]$service.loggedByService -replace "'", "''")' and $window"
                        foreach ($auditEvent in @(Invoke-MtGraphRequest -RelativeUri $definition.path -ApiVersion $definition.apiVersion -Filter $filter -QueryParameters @{ '$top' = 999 })) {
                            if (-not $auditEvent) { continue }
                            $events++
                            $change = ConvertFrom-MtEntraAuditEvent -AuditEvent $auditEvent -Source $definition -Type $types
                            if ($change) { $changes.Add($change) }
                        }
                    }
                    foreach ($id in $keyObjects) {
                        $keyWindow = $window
                        if ($followedBefore -notcontains $id) {
                            $keyWindow = "activityDateTime ge $($farthest.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)) and activityDateTime le $until"
                        }
                        $filter = "targetResources/any(t:t/id eq '$id') and $keyWindow"
                        foreach ($auditEvent in @(Invoke-MtGraphRequest -RelativeUri $definition.path -ApiVersion $definition.apiVersion -Filter $filter -QueryParameters @{ '$top' = 999 })) {
                            if (-not $auditEvent) { continue }
                            $events++
                            # Matched to this key object only: an event about two key objects (a member added to a group) is
                            # kept for each, under an id of its own.
                            $change = ConvertFrom-MtEntraAuditEvent -AuditEvent $auditEvent -Source $definition -KeyObject @($id) -Type @('-')
                            if ($change -and $change.key -eq $id) {
                                $change.id = "$($change.id):$id"
                                $changes.Add($change)
                            }
                        }
                    }
                } else {
                    # Intune ignores a filter on the resources, so the window is read and matched here.
                    foreach ($auditEvent in @(Invoke-MtGraphRequest -RelativeUri $definition.path -ApiVersion $definition.apiVersion -Filter $window -QueryParameters @{ '$top' = 999 })) {
                        if (-not $auditEvent) { continue }
                        $events++
                        $change = ConvertFrom-MtIntuneAuditEvent -AuditEvent $auditEvent -Source $definition -Type $types
                        if ($change) { $changes.Add($change) }
                    }
                }
            } catch {
                $graphError = Get-MtBackupGraphError -ErrorRecord $_
                $status = [string]$graphError.Reason
                $detail = [string]$graphError.Detail
                Write-Warning "The $name audit log could not be read ($status): $detail"
            }

            foreach ($change in $changes) {
                # objectId: the id the audit log names; key: the object's key in the store.
                $change.Insert(7, 'objectId', $change.key)
                if ($singletons.Contains([string]$change.type)) { $change.key = '' }
                Protect-MtBackupAuditChange -Change $change -PropertyName $redacted[[string]$change.type]
            }
            $written = 0
            if ($changes.Count -gt 0) { $written = Write-MtBackupAuditChange -Root $root -TenantId $tenantId -Change $changes.ToArray() -Confirm:$false }
            $record = [ordered]@{
                status     = $status
                detail     = $detail
                lastReadAt = $startedAt.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
                readFrom   = $(if ($previous -and $previous.readFrom) { $previous.readFrom } else { $null })
                readTo     = $(if ($previous) { $previous.readTo } else { $null })
                types      = [string[]]$(if ($previous) { $previousTypes } else { @() })
            }
            if ($status -eq 'complete') {
                if ($name -eq 'entra') { $entraComplete = $true }
                $record.types = [string[]]$types
                $record.readTo = $startedAt.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
                if (-not $record.readFrom -or ([datetime]$record.readFrom).ToUniversalTime() -gt $since) {
                    $record.readFrom = $since.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
                }
            }
            $state.sources | Add-Member -NotePropertyName $name -NotePropertyValue ([pscustomobject]$record) -Force
            $results.Add([pscustomobject]@{
                    Source  = $name
                    Status  = $status
                    Detail  = $detail
                    From    = $since
                    To      = $startedAt
                    Events  = $events
                    Changes = $written
                })
        }
        if ($entraComplete) {
            $state | Add-Member -NotePropertyName keyObjects -NotePropertyValue ([string[]]$keyObjects) -Force
        }
        Write-MtBackupAuditState -Root $root -TenantId $tenantId -State $state -Confirm:$false
    } finally {
        if ($lock) { $lock.Dispose() }
    }

    [pscustomobject]@{
        PSTypeName = 'Maester.BackupAuditHistorySummary'
        TenantId   = $tenantId
        Path       = $root
        Changes    = ($results | Measure-Object -Property Changes -Sum).Sum
        Sources    = [object[]]$results.ToArray()
    }
}
