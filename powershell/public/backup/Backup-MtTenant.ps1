function Backup-MtTenant {
    <#
    .SYNOPSIS
    Backs up the configuration of the connected tenant to a folder, as a versioned snapshot of JSON objects.

    .DESCRIPTION
    Backup-MtTenant reads every enabled entry of the backup catalogue (Get-MtBackupCatalogue) from Microsoft Graph
    and writes one snapshot to the backup store in -Path. It backs up configuration, such as policies and settings,
    not data such as mail or files.

    Reads go through Invoke-MtGraphRequest, so they share Maester's session cache, batching, paging and throttling
    retries. The child reads of a type (such as the assignments of every device configuration) are batched across
    all its objects, twenty to a request.

    The Exchange Online, Security & Compliance (Purview) and Teams settings are read with their Get- cmdlets over REST,
    the admin APIs their PowerShell modules use (Invoke-MtServiceCommand), with the tokens Connect-Maester -UseRest or
    Set-MtServiceToken keeps; no module is loaded. These reads run in the background, a few at a time per service,
    while the Graph types are read. The types of a service with no REST token are skipped, and the run says so.

    The Azure, Microsoft Fabric and Power Platform settings (Azure role assignments, policy and Defender plans at each
    management group and subscription the connection sees; Fabric tenant settings and their overrides; Power Platform
    tenant settings, environments and DLP policies) are read from Azure Resource Manager, the Fabric admin API and the
    Power Platform admin API with the connection Connect-Maester -Service Azure makes. Without it they are skipped. They
    need a role that can read them: Reader on the Azure scopes, the Fabric administrator role, and the Power Platform
    administrator role. Global Reader does not read the Fabric or Power Platform admin APIs; those types are then
    forbidden gaps.

    Each object is stored once, under the SHA-256 of its content, so an object that has not changed since the last
    snapshot takes no new space. The snapshot's manifest, written last, lists every object of the run, and every
    type that could not be read in full as a gap: a type that needs a permission the connection lacks (forbidden), a
    feature the tenant has no licence for (notLicensed), or a read that failed. A gap never stops the run.

    The store is a folder: maester-backup.json, objects/, snapshots/ and locks/. A run holds the tenant's lock while it
    writes, so two runs for the same tenant cannot write at once.

    With no options it backs up the configuration (the config tier). The large data sets of the directory tier (users,
    groups with their members and owners, service principals with their owners and app role assignments, app
    registrations, devices and delegated permission grants) are read only when the run asks for them:

    - -All reads every type: the configuration and every large data set.
    - -Type picks some. It takes catalogue types (entra/conditional-access-policy, wildcards allowed) and categories:
      Config (every config-tier type) and one per large data set, Users, Groups, ServicePrincipals, Applications,
      Devices and PermissionGrants. -Type Config, Users backs up the configuration and the users. A large data set is
      read when -Type names its category or its exact type (entra/user); a wildcard (entra/*) picks config types only.
    - -All and -Type cannot be used together: -All is everything. -Service narrows either of them.
    - -CloudUsersAndGroupsOnly leaves out the users and groups synced from on-premises Active Directory.

    The members and owners of groups, and the owners of service principals and app registrations, are read with Graph
    delta queries (one paged read for all of them, not one read per object). Users and groups are read incrementally:
    the first run reads them in full and keeps the delta link in its manifest, and the next run reads only what changed
    since then, reads each changed object again and writes a complete snapshot, in which the unchanged objects keep
    their stored files. A type is read in full when no snapshot of the last seven days can be continued (another scope
    or catalogue entry, a failed or partial read, an expired delta token), when its last full read is more than seven
    days old, when this session has already backed it up, or with -Full. The manifest records how each was read.

    The types a run does not read are listed in the manifest as skipped, so a comparison with a snapshot that has them
    reports them as not compared, not every user as removed. The manifest records what was selected (selection).

    While it runs, Backup-MtTenant shows its progress in the console the way Invoke-Maester shows its tests: on a terminal,
    a live dashboard with the type being backed up, its objects against the total (Graph counts the large directory
    types first; an incremental read shows the changes its delta query returned), the object being written, and the
    objects added, changed, removed and unchanged since the last snapshot that read each type; in CI, with redirected
    output or with MAESTER_OUTPUT_MODE set to Stream or Plain, a few plain lines instead. A summary follows. All of it is
    written to the host, so the summary object is the only output. The summary has the same counts: NewFiles,
    ComparedTypes, Added, Changed, Removed, Unchanged, Duration, and TypeResults with one row per type.

    Backup-MtTenant needs a Microsoft Graph connection (Connect-Maester) with the read permissions the catalogue
    entries list (Get-MtGraphScope -Backup). Exchange Online and Security & Compliance need a role that can read their
    configuration, such as Global Reader or View-Only Organization Management, and Teams the Teams Administrator or
    Global Reader role. Use -WhatIf to see what would be read without reading or writing anything.

    .EXAMPLE
    Connect-Maester
    Backup-MtTenant

    Backs up every enabled type to ./maester-backup and returns the snapshot summary.

    .EXAMPLE
    Backup-MtTenant -Path D:\Backups\contoso -Service entra

    Backs up the Entra types only.

    .EXAMPLE
    Backup-MtTenant -Type 'entra/conditional-access-policy', 'entra/named-location-policy' -WhatIf

    Lists the Graph reads that would back up Conditional Access policies and named locations.

    .EXAMPLE
    Connect-Maester -Service Graph, ExchangeOnline, SecurityCompliance, Teams -UseRest
    Backup-MtTenant

    Backs up the configuration with the Exchange Online, Purview and Teams settings, read over REST.

    .EXAMPLE
    Connect-Maester -Service Graph, Azure
    Backup-MtTenant -Service azure, fabric, power-platform

    Backs up the Azure governance settings, the Microsoft Fabric tenant settings and the Power Platform settings.

    .EXAMPLE
    Backup-MtTenant -All

    Backs up the configuration and every large data set of the directory tier: users, groups and their members and
    owners, service principals, app registrations, devices and delegated permission grants.

    .EXAMPLE
    Backup-MtTenant -Type Config, Users, Groups -CloudUsersAndGroupsOnly

    Backs up the configuration, and the users and groups that were created in the cloud, with the groups' members and
    owners. Users and groups synced from on-premises Active Directory are left out.

    .EXAMPLE
    Backup-MtTenant -Type ServicePrincipals, Applications -WhatIf

    Lists the Graph reads that would back up the service principals and app registrations, without the configuration.

    .EXAMPLE
    Backup-MtTenant -All -Full

    Backs up everything, and reads the users and groups in full even when the last snapshot could be continued with
    only their changes.

    .EXAMPLE
    Backup-MtTenant -OnEvent { param($e) if ($e.type -eq 'backup.type.finished') { Write-Host "$($e.backupType): $($e.objects)" } }

    Gives each event of the backup to the script block as it happens (backup.started, backup.type.started,
    backup.type.progress, backup.type.finished, backup.finished, and the requests and warnings), as
    Invoke-Maester -OnEvent does for a run. Use it to show the backup's progress in your own app.

    .EXAMPLE
    $snapshot = Backup-MtTenant
    $snapshot.Gaps | Format-Table type, key, reason, detail

    Shows what could not be backed up, and why.

    .EXAMPLE
    Backup-MtTenant -AuditHistory

    Backs up the configuration, then saves who changed the key configuration types since the last run, from the
    tenant's Entra and Intune audit logs (Backup-MtAuditHistory).

    .EXAMPLE
    Backup-MtTenant -All -CheckpointPath ./backup.checkpoint

    Backs up everything and saves each finished type in ./backup.checkpoint. When the backup is stopped, the same
    command continues it: the types that were read in full are kept, and the others are read.

    .LINK
    https://maester.dev/docs/commands/Backup-MtTenant
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Type')]
    [OutputType([pscustomobject])]
    param(
        # The folder of the backup store. It is created when it does not exist. Defaults to ./maester-backup.
        [Parameter(Position = 0)]
        [string] $Path = './maester-backup',

        # Only these types or categories. A value with a / is a catalogue type, such as entra/conditional-access-policy;
        # wildcards are allowed and pick config-tier types. A value without one is a category: Config (every config-tier
        # type), or a large data set: Users, Groups, ServicePrincipals, Applications, Devices or PermissionGrants. A large
        # data set is read when its category or its exact type is named. Cannot be used with -All.
        [Parameter(ParameterSetName = 'Type')]
        [string[]] $Type,

        # Read every type: the configuration and every large data set of the directory tier (users, groups with their
        # members and owners, service principals, app registrations, devices and delegated permission grants). Cannot be
        # used with -Type.
        [Parameter(Mandatory, ParameterSetName = 'All')]
        [switch] $All,

        # Only the types of these services, such as entra or intune. Wildcards are allowed.
        [Parameter()]
        [string[]] $Service,

        # Leave out the users and groups synced from on-premises Active Directory (onPremisesSyncEnabled). Graph leaves
        # out the synced groups, so their members and owners are not read; the synced users are read and then left out,
        # since Graph cannot filter the users' read with the manager it includes. The manifest records it, and a
        # comparison with a run without it reports users and groups as not compared.
        [Parameter()]
        [switch] $CloudUsersAndGroupsOnly,

        # Read every type in full, even one the last snapshot could be continued from with a delta query (users and
        # groups are read incrementally otherwise: only what changed since the last snapshot that read them).
        [Parameter()]
        [switch] $Full,

        # Also save who changed the key configuration since the last run, from the tenant's audit logs
        # (Backup-MtAuditHistory), to the same store once the snapshot is written. The summary's AuditHistory has the result.
        [Parameter()]
        [switch] $AuditHistory,

        # With -AuditHistory: the ids of users, groups, apps or devices whose changes are kept too (Backup-MtAuditHistory -KeyObject).
        [Parameter()]
        [string[]] $AuditKeyObject,

        # A script block that gets each event of the backup as it happens: backup.started, backup.type.started,
        # backup.type.progress, backup.type.finished and backup.finished, with the requests and warnings, in the format
        # of Invoke-Maester -OnEvent (https://maester.dev/docs/configuration/run-events#backup). It runs on the thread of
        # the backup, which waits for it, and it cannot break the backup: when it throws, the backup goes on without
        # events and warns once at the end. Inside Invoke-Maester -Backup the events go to the run's own -OnEvent.
        [Parameter()]
        [scriptblock] $OnEvent,

        # Save each finished type in this file, and continue from the file when it exists: the types it holds are not read
        # again. Use the same path to continue a backup that was stopped. Types that failed or were read in part are read
        # again. The snapshot is written only when every type is done, and the file is then deleted. It is used only by a
        # backup with the same options, Maester version, tenant and account, for 24 hours after the backup started, and
        # only while the store has no newer snapshot of the tenant.
        [Parameter()]
        [string] $CheckpointPath,

        # The folder of the catalogue. Defaults to the catalogue that ships with the module; used by Maester's tests.
        [Parameter(DontShow)]
        [string] $CataloguePath,

        # How the run is shown in the console. Auto: the live view and the summary. Embedded: the live view without
        # the summary (Invoke-Maester -Backup writes it under the summary of the tests). None: nothing.
        [Parameter(DontShow)]
        [ValidateSet('Auto', 'Embedded', 'None')]
        [string] $ConsoleView = 'Auto'
    )

    $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $catalogueParameters = @{}
    if ($CataloguePath) { $catalogueParameters.CataloguePath = $CataloguePath }
    $catalogue = @(Get-MtBackupCatalogue @catalogueParameters)

    # The categories -Type accepts: Config (the config tier) and the category of each large data set.
    $categoryNames = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($entry in $catalogue) { if ([string]$entry.category) { $null = $categoryNames.Add([string]$entry.category) } }
    $validCategories = @('Config') + @($categoryNames)

    # A -Type value with a / or a wildcard is a type pattern; any other value is a category.
    $typePatterns = [System.Collections.Generic.List[string]]::new()
    $categories = [System.Collections.Generic.List[string]]::new()
    foreach ($value in @($Type | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        if ($value.Contains('/') -or [System.Management.Automation.WildcardPattern]::ContainsWildcardCharacters($value)) {
            if (-not ($catalogue | Where-Object { [string]$_.type -like $value })) {
                throw "The backup catalogue has no type '$value'. Get-MtBackupCatalogue lists the types."
            }
            $typePatterns.Add($value)
        } else {
            $category = @($validCategories | Where-Object { $_ -eq $value })[0]
            if (-not $category) {
                throw [System.Management.Automation.ParameterBindingException]::new(
                    "'$value' is not a backup category. -Type takes a category ($($validCategories -join ', ')) or a catalogue type such as entra/conditional-access-policy (Get-MtBackupCatalogue lists the types).")
            }
            if (-not $categories.Contains($category)) { $categories.Add($category) }
        }
    }

    # Why a type is read: the option that selects it, shown by -WhatIf; $null when it is not selected.
    $selectedBy = {
        param($Entry)
        if ($Service -and -not ($Service | Where-Object { [string]$Entry.service -like $_ })) { return $null }
        $typeName = [string]$Entry.type
        if ([string]$Entry.tier -eq 'directory') {
            # A large data set is read only when the run asks for it by name: -All, its category or its exact type.
            if ($All) { return '-All' }
            if ($categories -contains [string]$Entry.category) { return "-Type $([string]$Entry.category)" }
            $exact = @($typePatterns | Where-Object { -not [System.Management.Automation.WildcardPattern]::ContainsWildcardCharacters($_) -and $_ -eq $typeName })[0]
            if ($exact) { return "-Type $typeName" }
            return $null
        }
        # The configuration is read by every run that names no -Type: -All adds only the large data sets.
        if ($All -or -not $Type) { return 'default' }
        if ($categories -contains 'Config') { return '-Type Config' }
        if ($typePatterns | Where-Object { $typeName -like $_ }) { return '-Type' }
        return $null
    }

    # A cmdlet entry is read over REST with the token Set-MtServiceToken keeps for its service; without one it is
    # skipped. Whether each service has a token is asked once.
    $serviceConnected = @{}
    $notConnected = [ordered]@{}
    $testServiceConnected = {
        param([string] $Name)
        if (-not $serviceConnected.ContainsKey($Name)) {
            try {
                $serviceConnected[$Name] = [bool](Get-MtServiceConnection -Service $Name)
            } catch {
                # An expired token: the types are read, and each reports the expiry as its gap.
                $serviceConnected[$Name] = $true
            }
        }
        $serviceConnected[$Name]
    }

    # A rest entry is read from Azure Resource Manager, Fabric or the Power Platform admin API with the connection
    # Connect-Maester -Service Azure made; without it the entry is skipped. Each endpoint is asked once.
    $restConnections = @{}
    $testRestConnected = {
        param([string] $Endpoint)
        if (-not $restConnections.ContainsKey($Endpoint)) { $restConnections[$Endpoint] = Get-MtBackupRestConnection -Endpoint $Endpoint }
        $restConnections[$Endpoint]
    }

    $selected = [System.Collections.Generic.List[object]]::new()
    $skipped = [System.Collections.Generic.List[object]]::new()
    $reasons = @{}
    $wildcardDirectory = 0
    foreach ($entry in $catalogue) {
        $reason = & $selectedBy $entry
        $kind = [string]$entry.source.kind
        $connectionName = if ($kind -eq 'cmdlet') { Get-MtBackupServiceConnectionName -Entry $entry } elseif ($kind -eq 'rest') { (& $testRestConnected ([string]$entry.source.endpoint)).Name } else { $null }
        $readable = $kind -eq 'graph' -or
            ($kind -eq 'cmdlet' -and $connectionName -and (& $testServiceConnected $connectionName)) -or
            ($kind -eq 'rest' -and (& $testRestConnected ([string]$entry.source.endpoint)).Connected)
        if ($reason -and $entry.enabled -eq $true -and $readable) {
            $selected.Add($entry)
            $reasons[[string]$entry.type] = $reason
            continue
        }
        if ($reason -and $entry.enabled -eq $true -and $connectionName) {
            if (-not $notConnected.Contains($connectionName)) { $notConnected[$connectionName] = 0 }
            $notConnected[$connectionName]++
            if ($kind -eq 'rest') {
                Write-Verbose "Backup: $($entry.type) is read from $($connectionName): $((& $testRestConnected ([string]$entry.source.endpoint)).Reason) It is skipped."
            } else {
                Write-Verbose "Backup: $($entry.type) is read over REST from $connectionName, which has no token in this session. It is skipped."
            }
        } elseif ($reason -and $entry.enabled -eq $true) {
            Write-Verbose "Backup: $($entry.type) is read with a $kind source, which Backup-MtTenant does not run yet. It is skipped."
        } elseif (-not $reason -and [string]$entry.tier -eq 'directory' -and $entry.enabled -eq $true -and
            ($typePatterns | Where-Object { [string]$entry.type -like $_ })) {
            $wildcardDirectory++
            Write-Verbose "Backup: $($entry.type) is a large data set, which a wildcard does not select. Name its category ($($entry.category)) or its type, or use -All. It is skipped."
        }
        $skipped.Add($entry)
    }

    # Said once per service, when the run picked its types by name (-Type or -Service); a default run backs up what the
    # session is connected to and says so in the verbose stream only.
    $restNames = @($restConnections.Values | ForEach-Object { $_.Name })
    foreach ($connectionName in $notConnected.Keys) {
        $message = if ($connectionName -in $restNames) {
            "Backup: $($notConnected[$connectionName]) $connectionName type(s) were skipped: the session has no $connectionName connection. Connect with Connect-Maester -Service Azure to back them up."
        } else {
            "Backup: $($notConnected[$connectionName]) $connectionName type(s) were skipped: the session has no REST token for $connectionName. Connect with Connect-Maester -UseRest or Set-MtServiceToken to back them up."
        }
        if ($Type -or $Service) { Write-Warning $message } else { Write-Verbose $message }
    }

    if ($selected.Count -eq 0) {
        if ($wildcardDirectory -gt 0) {
            Write-Warning 'The types that match the -Type and -Service given are large data sets of the directory tier, which a wildcard does not select. Name their category (such as Users) or exact type, or use -All. Nothing was backed up.'
        } else {
            Write-Warning 'No enabled backup catalogue entry matches the -Type and -Service given. Nothing was backed up.'
        }
        return
    }

    # The selected types that -CloudUsersAndGroupsOnly narrows: users and groups (catalogue entries with cloudOnly).
    $cloudOnlyTypes = @($selected | Where-Object { $_.source.cloudOnly } | ForEach-Object { [string]$_.type })
    if ($CloudUsersAndGroupsOnly -and $cloudOnlyTypes.Count -eq 0) {
        Write-Warning '-CloudUsersAndGroupsOnly applies to users and groups, which this run does not read. Add -Type Users, Groups or -All to read them.'
    }
    $selection = [ordered]@{
        all                     = [bool]$All
        type                    = if ($Type) { [string[]]@($Type) } else { $null }
        service                 = if ($Service) { [string[]]@($Service) } else { $null }
        # The large data sets the run read, by category.
        categories              = [string[]]@($selected | Where-Object { [string]$_.category } | ForEach-Object { [string]$_.category } | Sort-Object -Unique -Culture 'en-US')
        cloudUsersAndGroupsOnly = [bool]$CloudUsersAndGroupsOnly
    }

    if ($WhatIfPreference) {
        foreach ($entry in $selected) {
            $source = $entry.source
            if ([string]$source.kind -eq 'cmdlet') {
                $target = "Run $($source.command) over REST ($(Get-MtBackupServiceConnectionName -Entry $entry))"
                $reason = $reasons[[string]$entry.type]
                if ($reason -ne 'default') { $target = "$target [added by $reason]" }
                $null = $PSCmdlet.ShouldProcess($target, "Read $($entry.type)")
                continue
            }
            if ([string]$source.kind -eq 'rest') {
                $method = if ($source.method) { [string]$source.method } else { 'GET' }
                $target = "$method $($source.path) on $((& $testRestConnected ([string]$source.endpoint)).Name)"
                if ([string]$source.path -match '\{scope\}') { $target += " at each $((@($source.scope | Where-Object { $_ }) -join ' and ')) the connection sees" }
                foreach ($child in @($entry.children | Where-Object { $_ })) { $target += ", then GET $($child.path) for each object" }
                $reason = $reasons[[string]$entry.type]
                if ($reason -ne 'default') { $target = "$target [added by $reason]" }
                $null = $PSCmdlet.ShouldProcess($target, "Read $($entry.type)")
                continue
            }
            $apiVersion = if ($source.apiVersion) { $source.apiVersion } else { 'v1.0' }
            $sourceKeys = @($source.keys | Where-Object { $_ })
            $target = if ($sourceKeys) { "GET $apiVersion$($source.path)/{key} for each of $($sourceKeys.Count) keys" } else { "GET $apiVersion$($source.path)" }
            $isCloudOnly = $CloudUsersAndGroupsOnly -and $source.cloudOnly
            if ($isCloudOnly -and $source.cloudOnly.filter) { $target = "${target}?`$filter=$($source.cloudOnly.filter)" }
            if ([string]$entry.tier -eq 'directory') { $target = "$target (large data set, paged)" }
            $deltaSelect = @($source.delta.select | Where-Object { $_ })
            # A filtered cloud-only read takes no relationship from the delta query, which Graph cannot filter.
            if ($isCloudOnly -and $source.cloudOnly.filter) {
                $deltaSelect = @()
                if ($source.delta.incremental -eq $true) {
                    $target = "GET $apiVersion$($source.path)/delta?`$deltatoken=latest (the delta link only), then $target"
                    if (-not $Full) { $target += ' (or only the changes since the last snapshot that read it, from its delta link)' }
                }
            }
            if ($deltaSelect) {
                $deltaChildren = @($entry.children | Where-Object { $_ -and $_.ids -and $deltaSelect -contains [string]$_.property })
                $target = if ($deltaChildren) { "GET $apiVersion$($source.path)/delta (`$select with $($deltaSelect -join ', ')), then $target" } else { "GET $apiVersion$($source.path)/delta?`$deltatoken=latest (the delta link only), then $target" }
                if ($source.delta.incremental -eq $true -and -not $Full) { $target += ' (or only the changes since the last snapshot that read it, from its delta link)' }
            }
            foreach ($child in @($entry.children | Where-Object { $_ })) {
                $childVersion = if ($child.apiVersion) { $child.apiVersion } else { $apiVersion }
                if ($deltaSelect -contains [string]$child.property -and $child.ids) {
                    $target += ", $($child.property) from the delta query"
                    continue
                }
                $target += ", then GET $childVersion$($child.path) for each object"
            }
            # What adds the read: -All, -Type and the category or type it names, and what -CloudUsersAndGroupsOnly changes.
            $reason = $reasons[[string]$entry.type]
            if ($reason -ne 'default') { $target = "$target [added by $reason]" }
            if ($isCloudOnly) {
                $target += if ($source.cloudOnly.filter) {
                    ' [-CloudUsersAndGroupsOnly: Graph leaves out the objects synced from on-premises AD, and their children are not read]'
                } else {
                    " [-CloudUsersAndGroupsOnly: the objects synced from on-premises AD are read, then left out ($($source.cloudOnly.property) is true)]"
                }
            }
            $null = $PSCmdlet.ShouldProcess($target, "Read $($entry.type)")
        }
        $null = $PSCmdlet.ShouldProcess($root, "Write a snapshot of $($selected.Count) type(s) to the backup store")
        return
    }
    if (-not $PSCmdlet.ShouldProcess($root, "Write a snapshot of $($selected.Count) type(s) to the backup store")) { return }

    if (-not (Test-MtConnection -Service Graph)) {
        throw "Not connected to Microsoft Graph. Run 'Connect-Maester' first. For more information, use 'Get-Help Connect-Maester'."
    }
    $tenantId = [string](Get-MgContext).TenantId
    if ([string]::IsNullOrEmpty($tenantId)) { throw 'The Microsoft Graph connection does not name a tenant.' }

    $store = Get-MtBackupStore -Path $root
    $lock = Enter-MtBackupStoreLock -Store $store -TenantId $tenantId
    # The console view (Start-MtBackupView). While a dashboard it opened has the screen, the warnings and errors of the
    # run are kept and written after it, as Invoke-Maester does with its own.
    $completed = $false
    $checkpoint = $null
    $serviceReads = $null
    $mtDashboardWarnings = [System.Collections.ArrayList]::new()
    $mtDashboardErrors = [System.Collections.ArrayList]::new()
    $defaultParameterValues = $PSDefaultParameterValues
    # -OnEvent: the run events of this backup, unless it runs inside an Invoke-Maester run that has its own.
    $ownEvents = $false
    if ($OnEvent -and -not $__MtSession.RunEvents) {
        $__MtSession.RunEvents = @{
            Script = $OnEvent; Sequence = 0; Sending = $false; Failure = $null; Error = $null; TestId = $null; TestsStarted = $false
            Clock = [System.Diagnostics.Stopwatch]::StartNew()
            Messages = @(@{ Level = 'warning'; Records = $mtDashboardWarnings; Read = 0 }, @{ Level = 'error'; Records = $mtDashboardErrors; Read = 0 })
        }
        $ownEvents = $true
    }
    # Ends this backup's run events after backup.finished, and says once if the script block failed.
    $stopEvents = {
        if (-not $ownEvents) { return }
        $state = $__MtSession.RunEvents
        $__MtSession.RunEvents = $null
        $ownEvents = $false
        if ($state -and $state.Failure) { Write-Warning "The -OnEvent script block failed, so it got no more events of this backup. $($state.Failure)" }
        elseif ($state -and $state.Error) { Write-Warning "The -OnEvent script block reported an error. The first one: $($state.Error)" }
    }
    try {
        $invariant = [cultureinfo]::InvariantCulture
        # The id names the second the run starts in, so it is chosen inside the lock: a run that finished in this
        # same second has written its manifest by now, and this run waits for the next second rather than reuse its id.
        $tenantId = $tenantId.ToLowerInvariant()
        $startedAt = [datetime]::UtcNow
        $snapshotId = '{0}_{1}' -f $startedAt.ToString('yyyyMMddTHHmmssZ', $invariant), $tenantId
        for ($attempt = 1; Test-MtBackupSnapshot -Store $store -SnapshotId $snapshotId; $attempt++) {
            if ($attempt -gt 5) { throw "The backup store already has snapshot '$snapshotId', and no free snapshot id was found." }
            Write-Verbose "Backup: the store already has snapshot $snapshotId. Waiting for the next second."
            Start-Sleep -Milliseconds ([Math]::Max(1, 1001 - $startedAt.Millisecond))
            $startedAt = [datetime]::UtcNow
            $snapshotId = '{0}_{1}' -f $startedAt.ToString('yyyyMMddTHHmmssZ', $invariant), $tenantId
        }
        $typeRecords = [System.Collections.Generic.List[object]]::new()
        $gaps = [System.Collections.Generic.List[object]]::new()
        $objectCount = 0
        # What the console view and the summary show: new files, and the changes since the last snapshot that read each type.
        $newFileCount = 0
        $changeTotals = @{ Added = 0; Changed = 0; Removed = 0; Unchanged = 0; Compared = 0 }
        $typeResults = [System.Collections.Generic.List[object]]::new()
        $incrementalTypes = [System.Collections.Generic.List[string]]::new()
        # Incremental reads: the previous manifests, read once for every type, and the Graph endpoint a delta link
        # kept in one must name before it is used (resolved once, as Invoke-MtGraphRequest resolves it).
        $manifestCache = @{}
        # The Azure management groups and subscriptions the rest entries with a {scope} are read at, listed once.
        $restScopeCache = @{}
        $graphEndpoint = $null
        $graphEndpointResolved = $false
        # The tenant's snapshots before this one, listed once: the changes of each type are counted against the last
        # one that read it (Get-MtBackupPreviousType), with the manifests in the same cache as the delta reads.
        [string[]] $earlierSnapshots = @()
        $snapshotsListed = $true
        try {
            $earlierSnapshots = @(Get-MtBackupSnapshot -Store $store -TenantId $tenantId)
        } catch {
            $snapshotsListed = $false
            Write-Verbose "Backup: the earlier snapshots could not be listed ($($_.Exception.Message)). The changes are not counted."
        }

        if ($CheckpointPath) {
            $checkpointFile = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($CheckpointPath)
            try {
                $checkpointFingerprint = Get-MtCheckpointFingerprint -Value ([ordered]@{ store = $root; selection = $selection; full = [bool]$Full; catalogue = $CataloguePath })
                $checkpoint = Open-MtCheckpoint -Path $checkpointFile -Kind backup -Fingerprint $checkpointFingerprint
                # The saved types are older than a snapshot written since, and must not replace it as the latest.
                if ($checkpoint.Continued -and -not $snapshotsListed) {
                    Reset-MtCheckpoint -Checkpoint $checkpoint -Fingerprint $checkpointFingerprint
                    $checkpoint.Reason = 'the snapshots of the store could not be listed, so a newer one could be missed'
                } elseif ($checkpoint.Continued -and $earlierSnapshots.Count -and
                    [string]::CompareOrdinal(([string]$earlierSnapshots[-1]).Substring(0, 16), $checkpoint.StartedAt.ToString('yyyyMMddTHHmmssZ', $invariant)) -ge 0) {
                    Reset-MtCheckpoint -Checkpoint $checkpoint -Fingerprint $checkpointFingerprint
                    $checkpoint.Reason = 'the store has a newer snapshot of the tenant'
                }
                if ($checkpoint.Reason) { Write-Warning "The backup starts from its first type: '$checkpointFile' cannot be continued because $($checkpoint.Reason)." }
            } catch {
                Write-Warning "The backup cannot save its progress in '$checkpointFile': $($_.Exception.Message)"
                Close-MtCheckpoint -Checkpoint $checkpoint
                $checkpoint = $null
            }
        }
        # The types a stopped backup finished. A type is read again when a file it lists is no longer in the store.
        # Nor is it used when the service it was read from is connected as someone else now (Get-MtCheckpointConnection).
        $savedTypes = @{}
        $connectionOf = @{}
        if ($checkpoint) {
            foreach ($entry in $selected) {
                $serviceName = switch ([string]$entry.source.kind) {
                    'cmdlet' { Get-MtBackupServiceConnectionName -Entry $entry }
                    'rest' { @{ azureResourceManager = 'Azure'; fabric = 'Fabric'; powerPlatform = 'PowerPlatform' }[[string]$entry.source.endpoint] }
                }
                $serviceName = "$serviceName"
                if (-not $connectionOf.ContainsKey($serviceName)) { $connectionOf[$serviceName] = @(Get-MtCheckpointConnection -Service $serviceName) -join '|' }
                $connectionOf[[string]$entry.type] = $connectionOf[$serviceName]
            }
        }
        if ($checkpoint -and $checkpoint.Continued) {
            foreach ($entry in $selected) {
                $saved = $null
                if (-not $checkpoint.Items.TryGetValue([string]$entry.type, [ref] $saved)) { continue }
                if ([string]$saved.Connection -cne $connectionOf[[string]$entry.type]) { Write-Verbose "Backup: $($entry.type) is read again: its service is connected as another account."; continue }
                $missing = $false
                foreach ($ref in $saved.Record.objects) { if (-not (Test-MtBackupObject -Store $store -Sha256 ([string]$ref.sha256))) { $missing = $true; break } }
                if ($missing) { Write-Verbose "Backup: $($entry.type) is read again: the store no longer has all its files." } else { $savedTypes[[string]$entry.type] = $saved }
            }
            # The snapshot is from when its first type was read. Its id has the time it was continued, so it is the latest.
            $startedAt = $checkpoint.StartedAt
        }

        $viewParameters = @{
            SavedType = $savedTypes.Count
            TenantId = $tenantId; Path = $root; Selection = (Format-MtBackupSelection -Selection ([pscustomobject]$selection)); Type = [object[]]$selected.ToArray()
            SnapshotId = $snapshotId; Read = $(if ($Full) { 'full' } else { 'incremental' }); View = $ConsoleView
            PreviousSnapshotId = $(if ($earlierSnapshots.Count) { $earlierSnapshots[-1] } else { $null })
        }
        $view = Start-MtBackupView @viewParameters
        if ($view.OwnsRenderer -and $view.Mode -eq 'Dashboard') { $PSDefaultParameterValues = Get-MtDashboardMessageDefault -Default $defaultParameterValues }
        # The Exchange Online, Security & Compliance and Teams reads start now and run while the Graph types are read.
        $serviceReads = Start-MtBackupServiceRead -Entry ([object[]]@($selected | Where-Object { [string]$_.source.kind -eq 'cmdlet' -and -not $savedTypes.ContainsKey([string]$_.type) }))

        for ($i = 0; $i -lt $selected.Count; $i++) {
            $entry = $selected[$i]
            $typeName = [string]$entry.type
            if ($savedTypes.ContainsKey($typeName)) {
                # Finished before the backup was stopped: its objects are in the store and its record is in the checkpoint.
                $saved = $savedTypes[$typeName]
                $result = $saved.Result
                $counter = New-MtBackupChangeCounter
                $counter.Compared = [bool]$result.Compared
                $counter.SnapshotId = $result.ComparedWith
                foreach ($kind in 'Added', 'Changed', 'Removed', 'Unchanged') {
                    $counter[$kind] = [int]$result.$kind
                    if ($counter.Compared) { $changeTotals[$kind] += $counter[$kind] }
                }
                if ($counter.Compared) { $changeTotals.Compared++ }
                Start-MtBackupViewType -Entry $entry -Index ($i + 1) -Read ([string]$result.Read) -From $saved.Record.delta.from -Counter $counter
                $newFileCount += [int]$result.NewFiles
                $objectCount += [int]$result.Objects
                foreach ($gap in @($saved.Gaps)) { if ($gap) { $gaps.Add($gap) } }
                if ([string]$result.Read -eq 'incremental') { $incrementalTypes.Add($typeName) }
                $typeRecords.Add($saved.Record)
                $typeResults.Add([pscustomobject]$result)
                Complete-MtBackupViewType -Status ([string]$result.Status) -Objects ([int]$result.Objects) -NewFiles ([int]$result.NewFiles) -Gaps @($saved.Gaps)
                continue
            }
            $isCloudOnly = [bool]($CloudUsersAndGroupsOnly -and $entry.source.cloudOnly)
            $isIncremental = [bool]($entry.source.delta -and $entry.source.delta.incremental -eq $true)
            $deltaBase = $null
            $fingerprint = $null
            # Whether the record may keep the delta link the read gets: not when the session cache could answer the read
            # with responses older than that link (Test-MtBackupCachedRead), so no change is skipped by the next run.
            $keepLink = $true
            if ($isIncremental) {
                $fingerprint = Get-MtBackupDeltaFingerprint -Entry $entry -CloudOnly:$isCloudOnly
                if (Test-MtBackupCachedRead -Entry $entry) {
                    # An earlier backup run of the session (or a script that read the same way) cached responses for
                    # this type. They are used, as every read uses the cache, but they may be older than the delta link
                    # this run would get, so the type is read in full and its record keeps no link.
                    $keepLink = $false
                    Write-Verbose "Backup: $typeName is read in full, from the session cache where it can be, and keeps no delta link: this session has read it before. Clear-MtGraphCache starts afresh."
                } elseif ($Full) {
                    Write-Verbose "Backup: $typeName is read in full (-Full)."
                } else {
                    if (-not $graphEndpointResolved) {
                        $graphEndpointResolved = $true
                        $environment = [string](Get-MgContext).Environment
                        if ($environment) { $graphEndpoint = [string](Get-MgEnvironment -Name $environment -ErrorAction SilentlyContinue).GraphEndpoint }
                    }
                    if ([string]::IsNullOrEmpty($graphEndpoint)) {
                        # No endpoint to check a delta link against: never assume one, read in full.
                        Write-Verbose "Backup: $typeName is read in full: the Graph endpoint of the connection ('$environment') could not be resolved with Get-MgEnvironment."
                    } else {
                        $found = Get-MtBackupDeltaBase -Store $store -TenantId $tenantId -Entry $entry -Scope $(if ($isCloudOnly) { 'cloudOnly' } else { 'all' }) `
                            -Fingerprint $fingerprint -GraphEndpoint $graphEndpoint -ManifestCache $manifestCache
                        $deltaBase = $found.Base
                        if (-not $deltaBase) { Write-Verbose "Backup: $typeName is read in full: $($found.Reason)." }
                    }
                }
            }
            # The changes of the type are counted against the last snapshot that read it, in the same scope.
            $previousType = Get-MtBackupPreviousType -Store $store -TenantId $tenantId -Type $typeName -Scope $(if ($isCloudOnly) { 'cloudOnly' } else { 'all' }) `
                -SnapshotId $earlierSnapshots -ManifestCache $manifestCache
            $counter = New-MtBackupChangeCounter -Previous $previousType
            Start-MtBackupViewType -Entry $entry -Index ($i + 1) -Read $(if ($deltaBase) { 'incremental' } else { 'full' }) -From $(if ($deltaBase) { $deltaBase.SnapshotId }) -Counter $counter
            # The total of a large data set, before it is read, where Graph can count it cheaply. An incremental read's
            # total is the changes its delta query returns, which Read-MtBackupType gives the view.
            if (-not $deltaBase -and [string]$entry.tier -eq 'directory' -and $view.Mode -ne 'None') {
                Update-MtBackupView -Phase count
                $total = Get-MtBackupTypeCount -Entry $entry -CloudOnly:$isCloudOnly
                if ($null -ne $total) { Update-MtBackupView -Total $total -TotalKind objects }
            }
            try {
                if ([string]$entry.source.kind -eq 'cmdlet') {
                    # A failed background read is the type's gap, as the same read in the foreground would give it.
                    $failure = Receive-MtBackupServiceRead -Handle $serviceReads -Type $typeName
                    $read = Read-MtBackupServiceType -Entry $entry -Failure $failure
                } elseif ([string]$entry.source.kind -eq 'rest') {
                    $read = Read-MtBackupRestType -Entry $entry -TenantId $tenantId -ScopeCache $restScopeCache
                } else {
                    $read = Read-MtBackupType -Entry $entry -CloudOnly:$isCloudOnly -DeltaBase $deltaBase -Store $store
                }
            } catch {
                $read = [pscustomobject]@{ Type = $typeName; Status = 'failed'; Objects = @(); Gaps = @([ordered]@{ type = $typeName; key = $null; reason = 'failed'; detail = $_.Exception.Message }); Refs = @(); Delta = $null }
            }

            $refs = [System.Collections.Generic.List[object]]::new()
            $isIncrementalRead = [bool]($read.Delta -and $read.Delta.read -eq 'incremental')
            $typeNewFiles = 0
            Update-MtBackupView -Phase write -Total @($read.Objects).Count -TotalKind $(if ($isIncrementalRead) { 'changes' } else { 'objects' })
            foreach ($object in $read.Objects) {
                $json = ConvertTo-MtBackupJson -InputObject $object.Value
                # Written once, so the parsed object is let go now: a large data set is not held twice.
                $object.Value = $null
                $json = Protect-MtBackupJson -Json $json -PropertyName ([string[]]@($entry.redact | Where-Object { $_ }))
                # A cmdlet entry records the cmdlet it was read with, and rest as its API; a rest entry its path.
                $isCmdlet = [string]$entry.source.kind -eq 'cmdlet'
                $apiVersion = if ($isCmdlet -or [string]$entry.source.kind -eq 'rest') { 'rest' } elseif ($entry.source.apiVersion) { [string]$entry.source.apiVersion } else { 'v1.0' }
                $sourcePath = if ($isCmdlet) { [string]$entry.source.command } else { [string]$entry.source.path }
                $ref = Write-MtBackupObject -Store $store -Type $typeName -ApiVersion $apiVersion -Source $sourcePath `
                    -Key $object.Key -Name $object.Name -ObjectJson $json -VolatileProperty ([string[]]@($entry.volatile | Where-Object { $_ }))
                $refs.Add([ordered]@{ key = [string]$ref.Key; name = [string]$ref.Name; sha256 = [string]$ref.Sha256; contentHash = [string]$ref.ContentHash })
                if ($ref.PSObject.Properties['Written'] -and $ref.Written) { $typeNewFiles++ }
                $null = Add-MtBackupTypeChange -Counter $counter -Key ([string]$ref.Key) -ContentHash ([string]$ref.ContentHash)
                Update-MtBackupView -Name ([string]$ref.Name)
            }
            # An incremental read: the objects that did not change, as the previous snapshot lists them. Their files are
            # in the store already, and the engine checks that each one is when it writes the manifest.
            foreach ($ref in @($read.Refs)) {
                if (-not $ref) { continue }
                $refs.Add($ref)
                $null = Add-MtBackupTypeChange -Counter $counter -Key ([string]$ref.key) -ContentHash ([string]$ref.contentHash)
            }
            $null = Complete-MtBackupTypeChange -Counter $counter -Comparable:([string]$read.Status -in 'complete', 'partial')
            $newFileCount += $typeNewFiles
            if ($counter.Compared) {
                $changeTotals.Compared++
                foreach ($kind in 'Added', 'Changed', 'Removed', 'Unchanged') { $changeTotals[$kind] += $counter[$kind] }
            }
            $refs.Sort([System.Comparison[object]] { param($left, $right) [string]::CompareOrdinal($left.key, $right.key) })
            $objectCount += $refs.Count
            foreach ($gap in @($read.Gaps)) { $gaps.Add($gap) }
            $typeRecord = [ordered]@{ type = $typeName; status = [string]$read.Status; count = $refs.Count; objects = [object[]]$refs.ToArray() }
            # The scope of a type read with a narrower filter than every object: a comparison with a run that read it
            # in another scope reports it as not compared, not each object left out as removed.
            if ($isCloudOnly) { $typeRecord.Insert(3, 'scope', 'cloudOnly') }
            # How a type with a delta query was read: full or incremental, and for an incremental entry read in full, the
            # delta link the next run continues from, the fingerprint of the query and when the chain's full read was.
            if ($entry.source.delta) {
                $deltaInfo = $read.Delta
                $deltaRecord = [ordered]@{ read = if ($deltaInfo) { [string]$deltaInfo.read } else { 'full' } }
                if ($isIncremental -and $keepLink -and $read.KeepLink -ne $false -and $deltaInfo -and [string]$read.Status -eq 'complete' -and -not [string]::IsNullOrEmpty([string]$deltaInfo.link)) {
                    $deltaRecord.link = [string]$deltaInfo.link
                    $deltaRecord.fingerprint = $fingerprint
                    $deltaRecord.baseline = if ($deltaInfo.read -eq 'incremental') { [string]$deltaInfo.baseline } else { $startedAt.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant) }
                }
                if ($deltaInfo -and $deltaInfo.read -eq 'incremental') {
                    $deltaRecord.from = [string]$deltaInfo.from
                    $deltaRecord.changes = [int]$deltaInfo.changes
                    $incrementalTypes.Add($typeName)
                }
                $typeRecord.Insert(0, 'delta', $deltaRecord)
            }
            $typeRecords.Add($typeRecord)
            $typeGaps = @($read.Gaps | Where-Object { $_ })
            Complete-MtBackupViewType -Status ([string]$read.Status) -Objects $refs.Count -NewFiles $typeNewFiles -Gaps $typeGaps
            $typeResult = [ordered]@{
                Type         = $typeName
                Service      = Get-MtBackupServiceName -Service ([string]$entry.service)
                Status       = [string]$read.Status
                Read         = if ($isIncrementalRead) { 'incremental' } else { 'full' }
                Changes      = if ($isIncrementalRead) { [int]$read.Delta.changes } else { $null }
                Objects      = $refs.Count
                NewFiles     = $typeNewFiles
                Compared     = [bool]$counter.Compared
                ComparedWith = if ($counter.Compared) { $counter.SnapshotId } else { $null }
                Added        = $counter.Added
                Changed      = $counter.Changed
                Removed      = $counter.Removed
                Unchanged    = $counter.Unchanged
                Gaps         = $typeGaps.Count
            }
            $typeResults.Add([pscustomobject]$typeResult)
            # Saved after backup.type.finished, so a listener that stops the backup when it gets the event keeps the type
            # from being saved. A type that failed or was read in part is read again when the backup continues.
            if ($checkpoint -and [string]$read.Status -in 'complete', 'notLicensed') {
                Add-MtCheckpointItem -Checkpoint $checkpoint -Id $typeName -Value ([ordered]@{ Connection = $connectionOf[$typeName]; Record = $typeRecord; Result = $typeResult; Gaps = [object[]]$typeGaps })
            }
            $read = $null
        }
        foreach ($entry in $skipped) {
            $typeRecords.Add([ordered]@{ type = [string]$entry.type; status = 'skipped'; count = 0; objects = @() })
        }
        $typeRecords.Sort([System.Comparison[object]] { param($left, $right) [string]::CompareOrdinal($left.type, $right.type) })
        $status = if (@($typeRecords | Where-Object { $_.status -notin 'complete', 'skipped', 'notLicensed' }).Count -eq 0) { 'complete' } else { 'partial' }
        $completedAt = [datetime]::UtcNow
        $manifest = [ordered]@{
            formatVersion    = '1.0.0'
            snapshotId       = $snapshotId
            tenantId         = $tenantId
            startedAt        = $startedAt.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
            completedAt      = $completedAt.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
            maesterVersion   = [string](Get-MtModuleVersion)
            status           = $status
            # What the run selected: -All, -Type (as given), -Service, the large data sets read and
            # -CloudUsersAndGroupsOnly. The types it did not read are listed as skipped.
            selection        = $selection
            types            = [object[]]$typeRecords.ToArray()
            gaps             = [object[]]@($gaps)
        }
        # A backup that was stopped and continued: its types were read between startedAt and completedAt, with these breaks.
        if ($savedTypes.Count) { $manifest.continuedAt = [string[]]$checkpoint.ContinuedAt }
        $manifestPath = Write-MtBackupManifest -Store $store -ManifestJson (ConvertTo-Json -InputObject $manifest -Depth 20 -Compress)
        $completed = $true
    } finally {
        $PSDefaultParameterValues = $defaultParameterValues
        # The snapshot is written: there is nothing left to continue. A backup that was stopped keeps the file.
        Close-MtCheckpoint -Checkpoint $checkpoint -Remove:$completed
        Stop-MtBackupServiceRead -Handle $serviceReads
        if ($lock) { $lock.Dispose() }
        # A run that failed or was stopped gives the console back, without a summary.
        if (-not $completed) {
            try { Stop-MtBackupView -Message (@($mtDashboardWarnings) + @($mtDashboardErrors)) } finally { . $stopEvents }
        }
    }

    $auditSummary = $null
    if ($AuditHistory) {
        # A failed read of the audit logs never fails the snapshot: each source's status is in the summary.
        $auditEnded = $false
        # The dashboard is still on screen: its warnings are saved and shown when it closes, as during the snapshot.
        if ($view.OwnsRenderer -and $view.Mode -eq 'Dashboard') { $PSDefaultParameterValues = Get-MtDashboardMessageDefault -Default $defaultParameterValues }
        try {
            $auditSummary = Backup-MtAuditHistory -Path $root -KeyObject $AuditKeyObject -Confirm:$false -WhatIf:$false
            $auditEnded = $true
        } catch {
            Write-Warning "The audit history was not saved: $($_.Exception.Message)"
            $auditEnded = $true
        } finally {
            $PSDefaultParameterValues = $defaultParameterValues
            # Stopped while the audit logs were read: gives the console back and ends the run events, as above.
            if (-not $auditEnded) {
                try { Stop-MtBackupView -Message (@($mtDashboardWarnings) + @($mtDashboardErrors)) } finally { . $stopEvents }
            }
        }
    }

    $snapshotSummary = [pscustomobject]@{
        PSTypeName              = 'Maester.BackupSnapshotSummary'
        SnapshotId              = $snapshotId
        TenantId                = $tenantId
        Path                    = $root
        ManifestPath            = $manifestPath
        Status                  = $status
        Selection               = Format-MtBackupSelection -Selection ([pscustomobject]$selection)
        CloudUsersAndGroupsOnly = [bool]$CloudUsersAndGroupsOnly
        Types                   = @($typeRecords | Where-Object { $_.status -ne 'skipped' }).Count
        # The types read only for what changed since an earlier snapshot (delta queries); the others were read in full.
        Incremental             = [string[]]@($incrementalTypes)
        Objects                 = $objectCount
        Gaps                    = [object[]]@($gaps | ForEach-Object { [pscustomobject]$_ })
        # The objects whose file the store did not have yet; the others reused a file an earlier snapshot wrote.
        NewFiles                = $newFileCount
        # The changes since the last snapshot that read each type, for the types that could be compared with one
        # (ComparedTypes): none for a first backup, or a type read in another scope (-CloudUsersAndGroupsOnly).
        ComparedTypes           = $changeTotals.Compared
        Added                   = $changeTotals.Added
        Changed                 = $changeTotals.Changed
        Removed                 = $changeTotals.Removed
        Unchanged               = $changeTotals.Unchanged
        Duration                = $completedAt - $startedAt
        # One row per type read: its status, how it was read, its objects, new files, changes and gaps.
        TypeResults             = [object[]]$typeResults.ToArray()
        # With -AuditHistory: what Backup-MtAuditHistory saved (Sources, Changes); otherwise $null.
        AuditHistory            = $auditSummary
    }
    try {
        Stop-MtBackupView -Snapshot $snapshotSummary -Message (@($mtDashboardWarnings) + @($mtDashboardErrors))
    } finally {
        . $stopEvents
    }
    $snapshotSummary
}
