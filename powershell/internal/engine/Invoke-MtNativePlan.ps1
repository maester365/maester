function Invoke-MtNativePlan {
    <#
    .SYNOPSIS
    Runs the native tests of a plan through the engine and returns one result row per test or instance.

    .DESCRIPTION
    Stage 7 and 8 for native tests (design section 5.1). Custom test files are loaded into private
    modules, families are expanded through their InstanceSource, every test runs through the C#
    scheduler (Invoke-MtEngineRun) on the caller's runspace, and each outcome is turned into a result
    row with the 2.x fields plus the 3.0 fields (ConvertTo-MtNativeRow). Rows for tests that did not
    run are produced from the plan.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Rows from Resolve-MtNativePlan.
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Plan,
        [Parameter(Mandatory)] [pscustomobject] $RunConfig,
        [Parameter()] [AllowNull()] [pscustomobject] $Selection,
        # None, Normal, Detailed or Diagnostic (design section 5.4).
        [Parameter()] [string] $Verbosity = 'None',
        # When provided, result rows are added here instead of written to the output stream so progress lines
        # can stream directly to the output pipeline (used in Azure Automation runbooks without -PassThru).
        [Parameter()] [AllowNull()] [System.Collections.Generic.List[object]] $ResultList,
        # From Open-MtCheckpoint: the tests with a saved result keep it, and each test that finishes is saved.
        [Parameter()] [AllowNull()] [hashtable] $Checkpoint
    )

    $maester = $ExecutionContext.SessionState.Module
    if (-not $__MtSession.NativeTestInfo) { $__MtSession.NativeTestInfo = @{} }
    if (-not $__MtSession.NativeReturnValue) { $__MtSession.NativeReturnValue = @{} }
    $rows = [System.Collections.Generic.List[object]]::new()
    $workItems = [System.Collections.Generic.List[object]]::new()
    $savedIds = [System.Collections.Generic.List[string]]::new()
    $fileHashes = @{}
    $connections = @{}
    # The facts and attachments of saved tests, put back at the place each test has in the run.
    $pendingFacts = [System.Collections.Generic.Queue[object]]::new()
    $started = @{ Count = 0 }

    # The events of an Invoke-Maester -OnEvent run. A test or an instance source that calls Invoke-MtTest comes here
    # too: its tests are part of that test, not of the run.
    $events = $null
    if ($__MtSession.RunEvents -and -not $__MtSession.RunEvents.TestsStarted) {
        $events = $__MtSession.RunEvents
        $events.TestsStarted = $true
    }

    # Packs: one private module per pack, with its helpers, connectors and modules (Maester Packs design, section 4.4).
    $packModules = @{}
    foreach ($packGroup in ($Plan | Where-Object { $_.Disposition -eq 'Run' -and $_.Test.PSObject.Properties['PackId'] -and $_.Test.PackId } | Group-Object { $_.Test.PackId })) {
        try {
            $pack = @($script:__MtPackSet) | Where-Object { $_.Id -eq $packGroup.Name } | Select-Object -First 1
            if (-not $pack) { throw "the pack $($packGroup.Name) did not pass the loader gate in this session." }
            $packModules[$packGroup.Name] = Import-MtPackModule -Pack $pack -PackSet @($script:__MtPackSet)
        } catch {
            foreach ($p in $packGroup.Group) {
                $p.Disposition = 'Error'; $p.ReasonCode = 'PackLoadFailed'
                $p.ReasonDetail = "The pack $($packGroup.Name) could not be loaded: $($_.Exception.Message)"
            }
        }
    }

    # Custom files: one private module per file.
    $modules = @{}
    foreach ($fileGroup in ($Plan | Where-Object { $_.Disposition -eq 'Run' -and -not $_.Test.BuiltIn -and -not ($_.Test.PSObject.Properties['PackId'] -and $_.Test.PackId) } | Group-Object { $_.Test.File })) {
        try {
            $modules[$fileGroup.Name] = Import-MtCustomTestFile -Path $fileGroup.Name
        } catch {
            foreach ($p in $fileGroup.Group) {
                $p.Disposition = 'Error'; $p.ReasonCode = 'LoadFailed'
                $p.ReasonDetail = "The file could not be loaded: $($_.Exception.Message)"
            }
        }
    }

    foreach ($p in $Plan) {
        if ($p.Disposition -ne 'Run') { $rows.Add((ConvertTo-MtNativeRow -PlanRow $p)); continue }
        $module = if ($p.Test.BuiltIn) { $maester } elseif ($p.Test.PSObject.Properties['PackId'] -and $p.Test.PackId) { $packModules[$p.Test.PackId] } else { $modules[$p.Test.File] }
        $markdown = Get-MtNativeTestMarkdown -Test $p.Test

        if (-not $p.Test.InstanceSource) {
            $__MtSession.NativeTestInfo[$p.Test.Id] = @{ FunctionName = $p.Test.FunctionName; Markdown = $markdown }
            Clear-MtNativeTestState -Id $p.Test.Id
            $hash = $null
            if ($Checkpoint) {
                $hash = Get-MtTestCheckpointHash -PlanRow $p -FileHash $fileHashes -Connection $connections
                $saved = Restore-MtRunCheckpointRow -Checkpoint $Checkpoint -Id $p.Test.Id -Hash $hash -PendingFact $pendingFacts -Before $workItems.Count
                if ($saved) { $rows.Add($saved); $savedIds.Add([string]$p.Test.Id); continue }
            }
            $item = New-MtNativeWorkItem -PlanRow $p -Id $p.Test.Id -Module $module -Parameters $p.Parameters
            $item.Tag.CheckpointHash = $hash
            $workItems.Add($item)
            continue
        }

        # A family: the instance source runs in the execute stage, never during discovery.
        $expansion = Expand-MtTestFamily -PlanRow $p -Module $module -RunConfig $RunConfig -Selection $Selection -RunEvent $events
        foreach ($r in $expansion.Rows) { $rows.Add($r) }
        foreach ($instance in $expansion.Instances) {
            $instanceId = "$($p.Test.Id).$($instance.Id)"
            $__MtSession.NativeTestInfo[$instanceId] = @{ FunctionName = $p.Test.FunctionName; Markdown = $markdown }
            Clear-MtNativeTestState -Id $instanceId
            # The plan row of this instance: the family's, or its own when a config row for the instance
            # sets parameters or a timeout.
            $instanceRow = if ($expansion.PlanRows.ContainsKey([string]$instance.Id)) { $expansion.PlanRows[[string]$instance.Id] } else { $p }
            $hash = $null
            if ($Checkpoint) {
                $hash = Get-MtTestCheckpointHash -PlanRow $instanceRow -Instance $instance -FileHash $fileHashes -Connection $connections
                $saved = Restore-MtRunCheckpointRow -Checkpoint $Checkpoint -Id $instanceId -Hash $hash -PendingFact $pendingFacts -Before $workItems.Count
                if ($saved) { $rows.Add($saved); $savedIds.Add($instanceId); continue }
            }
            $parameters = @{} + $instanceRow.Parameters
            $parameters['Instance'] = $instance
            $item = New-MtNativeWorkItem -PlanRow $instanceRow -Id $instanceId -Module $module -Parameters $parameters -Instance $instance
            $item.Tag.CheckpointHash = $hash
            $workItems.Add($item)
        }
    }

    if ($events) { Send-MtRunPlanEvent -WorkItem $workItems.ToArray() -Row $rows.ToArray() -SavedId $savedIds.ToArray() }

    if ($workItems.Count -gt 0) {
        # Console output (design section 5.4 and docs/proposals/maester-3.0-console-output.md): an interactive
        # run draws the live status region; Stream and Plain write lines, with a heartbeat and log groups in CI.
        $console = if ($__MtSession.Console) { $__MtSession.Console } else { Get-MtConsoleMode }
        # Invoke-Maester creates the renderer of an interactive run; a run started another way gets its own.
        $renderer = $null
        $ownRenderer = $false
        if ($console.Mode -eq 'Interactive') {
            $renderer = $script:__MtConsoleRenderer
            if (-not $renderer) { $renderer = New-MtConsoleRenderer -Console $console; $ownRenderer = $true }
        }

        # One lane per product. Title and order come from the taxonomy registry, then the others by name
        # (a product the registry does not know, and Other for tests without one). A product whose tests are
        # all skipped gets a lane too, so the dashboard shows why nothing runs for it.
        $laneOf = { param($test) Get-MtProductLane -Product $test.Product }
        $laneTotals = [ordered]@{}
        $productOrder = [System.Collections.Generic.List[string]]@((Get-MtTaxonomy).Products.Name)
        foreach ($item in ($workItems | Sort-Object { $i = $productOrder.IndexOf($_.Group); if ($i -lt 0) { 999 } else { $i } }, Group)) { $laneTotals[$item.Group] = 1 + [int]$laneTotals[$item.Group] }
        $laneNotes = @{}
        foreach ($group in ($Plan | Where-Object { $_.Disposition -eq 'Skipped' } | Group-Object { & $laneOf $_.Test })) {
            if (-not $laneTotals.Contains($group.Name)) { $laneTotals[$group.Name] = 0; $laneNotes[$group.Name] = "$($group.Count) skipped" }
        }
        $laneNames = [string[]]@($laneTotals.Keys)
        $ci = if ($console.Mode -ne 'Interactive') { $console.CI } else { $null }
        $isAzureAutomation = [bool]($console.PSObject.Properties['AzureAutomation'] -and $console.AzureAutomation)
        $emitHeartbeat = [bool]($ci -or $isAzureAutomation)
        $streamOutput = $null -ne $ResultList
        $heartbeat = @{ Done = 0; Failed = 0; Total = $workItems.Count; Clock = [System.Diagnostics.Stopwatch]::StartNew(); Last = [System.Diagnostics.Stopwatch]::StartNew() }

        $writeStartLines = $Verbosity -in 'Detailed', 'Diagnostic'
        $writeResultLines = $Verbosity -ne 'None'

        # Rows are made as each test finishes, so the live counts use the same result as the report.
        $converted = @{}
        $streamedLines = $null
        if ($streamOutput) { $streamedLines = [System.Collections.Concurrent.ConcurrentQueue[string]]::new() }
        $starting = {
            param($item)
            if ($Checkpoint) {
                while ($pendingFacts.Count -and $pendingFacts.Peek().Before -le $started.Count) { $next = $pendingFacts.Dequeue(); Restore-MtRunCheckpointFact -Fact $next.Facts -Attachment $next.Attachments }
                $started.Count++
                # What the last test, or an instance source, recorded is not this test's.
                $Checkpoint.Facts.Clear()
                $Checkpoint.Attachments.Clear()
                if ($__MtSession.RunEvents) { $__MtSession.RunEvents.FailedRequests = [System.Collections.Generic.HashSet[string]]::new() }
            }
            if ($events) {
                $events.TestId = [string]$item.Id
                Send-MtRunEvent 'test.started' @{ id = [string]$item.Id }
            }
            # Console output must never fail a test run.
            try {
                if (-not $renderer -and $writeStartLines) {
                    $startLine = Format-MtConsoleText "Running $(ConvertTo-MtConsoleSafeText $item.Id -Console $console)" -Style Dim -Console $console
                    # Inside Invoke-MtEngineRun, ScriptBlock.Invoke discards Stream 1; queue for the outer streaming consumer.
                    if ($streamOutput) { $streamedLines.Enqueue($startLine) } else { Write-MtConsoleLine $startLine }
                }
            } catch { Write-Debug "Console output failed for $($item.Id): $_" }
        }
        $finished = {
            param($result)
            # The box of what the test wrote with Write-MtTestOutput closes with it.
            if ($script:__MtTestOutput) { Write-MtTestOutput -Complete }
            $foreignWarning = $null
            $foreign = Remove-MtForeignModule -WarningAction SilentlyContinue -WarningVariable foreignWarning
            if ($foreignWarning) {
                if ($renderer) { $renderer.Pause() }
                try { foreach ($w in $foreignWarning) { Write-Warning $w.Message } } finally { if ($renderer) { $renderer.Resume() } }
            }
            $row = ConvertTo-MtNativeRow -PlanRow $result.Tag.PlanRow -RunResult $result -Instance $result.Tag.Instance -ForeignModuleLoaded:$foreign
            $converted[$result] = $row
            # The row is kept before anything is drawn: a console failure must never cost the run its results.
            if (-not $streamOutput) {
                try {
                    if ($renderer) {
                        $renderer.ItemFinished([string]$result.Id, [string]$row.Result, [string]$row.Severity)
                        # The dashboard has no scrollback: what the test wrote is replayed once the screen is restored.
                        if ($renderer.IsFullScreen -and ($result.Warnings.Count + $result.Verbose.Count + $result.Debug.Count + $result.Information.Count) -gt 0) { Add-MtDeferredOutput -RunResult $result }
                    }
                    if ($writeResultLines) { Write-MtNativeResultLine -Row $row -Console $console }
                    $heartbeat.Done++
                    if ($row.Result -in 'Failed', 'Error') { $heartbeat.Failed++ }
                    if ($emitHeartbeat -and $heartbeat.Done -lt $heartbeat.Total -and ($heartbeat.Done % 50 -eq 0 -or $heartbeat.Last.Elapsed.TotalSeconds -ge 10)) {
                        Write-MtRunHeartbeat -Done $heartbeat.Done -Total $heartbeat.Total -Failed $heartbeat.Failed -Elapsed $heartbeat.Clock.Elapsed -Console $console
                        $heartbeat.Last.Restart()
                    }
                } catch { Write-Debug "Console output failed for $($result.Id): $_" }
            }
            if ($events) {
                foreach ($w in $result.Warnings) { Send-MtRunEvent 'log' ([ordered]@{ level = 'warning'; message = [string]$w.Message; testId = [string]$result.Id }) }
                Send-MtRunEvent 'test.finished' ([ordered]@{
                        id = [string]$result.Id; result = [string]$row.Result; severity = [string]$row.Severity
                        seconds = [math]::Round($result.Duration.TotalSeconds, 3); reasonCode = [string]$row.ReasonCode; reason = [string]$row.ReasonDetail
                    })
                $events.TestId = $null
            }
            # After the event: a listener that stops the run when it gets one keeps the test from being saved.
            if ($Checkpoint -and -not $foreign) { Save-MtRunCheckpointRow -Checkpoint $Checkpoint -Row $row -Hash $result.Tag.CheckpointHash }
        }

        if ($ci) { Write-MtCIGroup -Name "Maester: $($workItems.Count) native tests" -Console $console }
        $results = [System.Collections.Generic.List[object]]::new()
        $engineFailure = $null
        $previousInTestRun = $script:__MtInTestRun
        $previousStreamedQueue = $script:__MtStreamedOutputQueue
        $script:__MtInTestRun = $true
        if ($streamOutput) { $script:__MtStreamedOutputQueue = $streamedLines }
        try {
            if ($renderer) {
                # The attributes of the tests, once: the insight panels of the dashboard count the results by them.
                try { Set-MtDashboardTestInfo -Renderer $renderer -WorkItem $workItems.ToArray() }
                catch { Write-Debug "Console renderer test info failed: $_" }
                try { $renderer.Start($workItems.Count, $laneNames, [int[]]@($laneNames | ForEach-Object { $laneTotals[$_] }), [string[]]@($laneNames | ForEach-Object { $laneNotes[$_] })) }
                catch { Write-Debug "Console renderer start failed: $_" }
            }
            try {
                if ($streamOutput) {
                    Invoke-MtEngineRun -WorkItem $workItems.ToArray() -Module $maester -OnItemStarting $starting -OnItemFinished $finished -Renderer $renderer | ForEach-Object {
                        $r = $_
                        $results.Add($r)
                        $row = if ($converted.ContainsKey($r)) { $converted[$r] } else { ConvertTo-MtNativeRow -PlanRow $r.Tag.PlanRow -RunResult $r -Instance $r.Tag.Instance }
                        try {
                            $dequeued = [ref]([string]$null)
                            while ($streamedLines.TryDequeue($dequeued)) { Write-MtConsoleLine $dequeued.Value }
                            if ($writeResultLines) { Write-MtNativeResultLine -Row $row -Console $console }
                            $heartbeat.Done++
                            if ($row.Result -in 'Failed', 'Error') { $heartbeat.Failed++ }
                            if ($emitHeartbeat -and $heartbeat.Done -lt $heartbeat.Total -and ($heartbeat.Done % 50 -eq 0 -or $heartbeat.Last.Elapsed.TotalSeconds -ge 10)) {
                                Write-MtRunHeartbeat -Done $heartbeat.Done -Total $heartbeat.Total -Failed $heartbeat.Failed -Elapsed $heartbeat.Clock.Elapsed -Console $console
                                $heartbeat.Last.Restart()
                            }
                        } catch { Write-Debug "Console output failed for $($r.Id): $_" }
                    }
                } else {
                    foreach ($r in @(Invoke-MtEngineRun -WorkItem $workItems.ToArray() -Module $maester -OnItemStarting $starting -OnItemFinished $finished -Renderer $renderer)) {
                        $results.Add($r)
                    }
                }
            } catch [System.Management.Automation.PipelineStoppedException] {
                throw
            } catch {
                # The engine failed part way. The tests that finished keep their rows; the failure is reported after them.
                $engineFailure = $_
            }
        } finally {
            $script:__MtInTestRun = $previousInTestRun
            $script:__MtStreamedOutputQueue = $previousStreamedQueue
            if ($streamedLines) {
                try {
                    $dequeued = [ref]([string]$null)
                    while ($streamedLines.TryDequeue($dequeued)) { Write-MtConsoleLine $dequeued.Value }
                } catch { Write-Debug "Failed draining queued console line: $_" }
            }
            if ($renderer) {
                try { $renderer.Stop() } catch { Write-Debug "Console renderer stop failed: $_" }
                if ($ownRenderer) { $script:__MtConsoleRenderer = $null }
            }
            if ($ci) { Write-MtCIGroup -End -Console $console }
        }
        if ($engineFailure) {
            # Recover rows made as each test finished, in the order of the work items (mutually exclusive with $results
            # so results already streamed before the failure are not appended twice).
            foreach ($item in $workItems) {
                $done = $converted.Keys | Where-Object { [object]::ReferenceEquals($_.Tag, $item.Tag) -or $_.Id -eq $item.Id } | Select-Object -First 1
                if ($done) { $rows.Add($converted[$done]) }
            }
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new("The test run stopped early: $($engineFailure.Exception.Message) $($rows.Count) result(s) were kept.", $engineFailure.Exception),
                    'MaesterEngineRunFailed', [System.Management.Automation.ErrorCategory]::OperationStopped, $null))
        } else {
            foreach ($result in $results) {
                # Items the run never started (Ctrl+C) get a result but no OnItemFinished call.
                $row = if ($converted.ContainsKey($result)) { $converted[$result] } else { ConvertTo-MtNativeRow -PlanRow $result.Tag.PlanRow -RunResult $result -Instance $result.Tag.Instance }
                $rows.Add($row)
            }
        }
    }
    # The saved tests that come after the last test that ran.
    while ($pendingFacts.Count) { $next = $pendingFacts.Dequeue(); Restore-MtRunCheckpointFact -Fact $next.Facts -Attachment $next.Attachments }
    if ($null -ne $ResultList) {
        foreach ($row in $rows) { $ResultList.Add($row) }
        return
    }
    $rows.ToArray()
}

function Clear-MtNativeTestState {
    <#
    .SYNOPSIS
    Forgets the result detail and return value an earlier run left for a test, so they cannot leak into this run.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Clears in-memory session state only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Id
    )
    if ($__MtSession.TestResultDetail -and $__MtSession.TestResultDetail.ContainsKey($Id)) { $null = $__MtSession.TestResultDetail.Remove($Id) }
    if ($__MtSession.NativeReturnValue -and $__MtSession.NativeReturnValue.ContainsKey($Id)) { $null = $__MtSession.NativeReturnValue.Remove($Id) }
    if ($__MtSession.SettingRead -and $__MtSession.SettingRead.ContainsKey($Id)) { $null = $__MtSession.SettingRead.Remove($Id) }
}

function New-MtNativeWorkItem {
    <#
    .SYNOPSIS
    Creates the engine work item for one native test or family instance.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object only.')]
    [CmdletBinding()]
    [OutputType([Maester.Engine.MtWorkItem])]
    param(
        [Parameter(Mandatory)] [object] $PlanRow,
        [Parameter(Mandatory)] [string] $Id,
        [Parameter()] [AllowNull()] [psmoduleinfo] $Module,
        [Parameter()] [hashtable] $Parameters = @{},
        [Parameter()] [AllowNull()] [object] $Instance
    )
    $item = [Maester.Engine.MtWorkItem]::new()
    $item.Id = $Id
    $item.Command = $PlanRow.Test.FunctionName
    $item.Group = Get-MtProductLane -Product $PlanRow.Test.Product
    $instanceTitle = Get-MtInstanceValue -Instance $Instance -Name 'Title'
    $item.Title = if ($instanceTitle) { [string]$instanceTitle } else { [string]$PlanRow.Test.Title }
    $item.Parameters = $Parameters
    $item.Module = $Module
    $item.Lane = 'Main'
    $item.Exclusive = [bool]$PlanRow.Test.Exclusive
    if ($PlanRow.TimeoutSeconds -gt 0) { $item.TimeoutSeconds = $PlanRow.TimeoutSeconds }
    $item.Tag = @{ PlanRow = $PlanRow; Instance = $Instance }
    $item
}

function Get-MtInstanceValue {
    <#
    .SYNOPSIS
    Reads an optional field (Title, Severity, Tag, Product and the other attributes) of a family instance, which an instance source can return as
    an object or as a hashtable. Returns $null when the instance does not have it.
    #>
    [CmdletBinding()]
    param(
        [Parameter()] [AllowNull()] [object] $Instance,
        [Parameter(Mandatory)] [string] $Name
    )

    if ($null -eq $Instance) { return $null }
    if ($Instance -is [System.Collections.IDictionary]) {
        if ($Instance.Contains($Name)) { return $Instance[$Name] }
        return $null
    }
    $property = $Instance.PSObject.Properties[$Name]
    if ($property) { return $property.Value }
    $null
}

function Expand-MtTestFamily {
    <#
    .SYNOPSIS
    Calls a family's InstanceSource and returns the instances to run and the rows for those that do not.

    .DESCRIPTION
    The source returns one object per instance: Id (the suffix; required, unique,
    ^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$) and optional Title, Severity, Tag, Fields, Data and attribute values (design section 10; see Get-MtInstanceAttribute).
    A source that throws gives one Error row on the parent ID (InstanceSourceFailed); no instances give
    one Skipped row (NoInstances); an invalid or repeated suffix gives one Error row (InvalidInstanceId).
    Instances that an instance-level ID pattern, -ExcludeTestId or a disabled TestSettings row deselects
    get NotRun rows on their instance IDs.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [object] $PlanRow,
        [Parameter()] [AllowNull()] [psmoduleinfo] $Module,
        [Parameter(Mandatory)] [pscustomobject] $RunConfig,
        [Parameter()] [AllowNull()] [pscustomobject] $Selection,
        # The state of -OnEvent when this family is one of the run's own.
        [Parameter()] [AllowNull()] [hashtable] $RunEvent
    )

    $test = $PlanRow.Test
    $parentRow = {
        param($disposition, $code, $detail)
        $copy = [pscustomobject]@{} ; foreach ($prop in $PlanRow.PSObject.Properties) { $copy | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value }
        $copy.Disposition = $disposition; $copy.ReasonCode = $code; $copy.ReasonDetail = $detail
        ConvertTo-MtNativeRow -PlanRow $copy
    }

    # The source runs through the engine, like a test: under a timeout, with a stop request honoured, and
    # with exit or a stray break contained. It runs as the parent test, so Add-MtTestResultDetail
    # -SkippedBecause in it skips the family (for example when the feature the family enumerates is not
    # enabled in the tenant). Its timeout is the family's own: the source gets that long, and then each
    # instance gets that long again.
    $sourceItem = [Maester.Engine.MtWorkItem]::new()
    $sourceItem.Id = $test.Id
    $sourceItem.Command = $test.InstanceSource
    $sourceItem.Title = [string]$test.Title
    $sourceItem.Module = $Module
    $sourceItem.Lane = 'Main'
    # Only parameters explicitly declared by both functions reach the source. Use the actual bound values,
    # not EffectiveParameters, which can contain redacted values; defaults come from the test declaration.
    $findSource = { param($name) Get-Command -Name $name -CommandType Function -ErrorAction SilentlyContinue }
    $sourceCommand = if ($Module) { & $Module $findSource $test.InstanceSource } else { & $findSource $test.InstanceSource }
    $sourceParameters = @{}
    if ($sourceCommand) {
        foreach ($parameter in @($test.Parameters | Where-Object { -not $_.EngineOwned })) {
            if (-not $sourceCommand.Parameters.ContainsKey($parameter.Name)) { continue }
            if ($PlanRow.Parameters.ContainsKey($parameter.Name)) {
                $sourceParameters[$parameter.Name] = $PlanRow.Parameters[$parameter.Name]
            } elseif ($parameter.HasDefault) {
                $sourceParameters[$parameter.Name] = $parameter.Default
            }
        }
    }
    $sourceItem.Parameters = $sourceParameters
    if ($PlanRow.TimeoutSeconds -gt 0) { $sourceItem.TimeoutSeconds = $PlanRow.TimeoutSeconds }
    # What the source writes and requests is sent to -OnEvent with the ID of the family.
    if ($RunEvent) { $RunEvent.TestId = [string]$test.Id }
    $previousInTestRun = $script:__MtInTestRun
    $script:__MtInTestRun = $true
    try {
        $source = @(Invoke-MtEngineRun -WorkItem $sourceItem -Module $ExecutionContext.SessionState.Module) | Select-Object -First 1
    } finally {
        $script:__MtInTestRun = $previousInTestRun
    }
    # The box of what the source wrote with Write-MtTestOutput closes with it.
    Write-MtTestOutput -Complete
    if ($RunEvent) { $RunEvent.TestId = $null }
    $empty = @{ Instances = @(); PlanRows = @{} }
    switch ([string]$source.Status) {
        'Completed' { $instances = @($source.Output | Where-Object { $null -ne $_ }) }
        # Add-MtTestResultDetail puts 'Skipped: ' before the reason, and the report says so again.
        'Skipped' { return [pscustomobject]($empty + @{ Rows = @(& $parentRow 'Skipped' 'TestSkipped' ([string]$source.Reason -replace '^Skipped: ')) }) }
        'Timeout' {
            return [pscustomobject]($empty + @{ Rows = @(& $parentRow 'Error' 'InstanceSourceFailed' "The instance source $($test.InstanceSource) did not finish within $($PlanRow.TimeoutSeconds) seconds.") })
        }
        default {
            return [pscustomobject]($empty + @{ Rows = @(& $parentRow 'Error' 'InstanceSourceFailed' "The instance source $($test.InstanceSource) failed: $($source.Reason)") })
        }
    }
    if ($instances.Count -eq 0) {
        return [pscustomobject]($empty + @{ Rows = @(& $parentRow 'Skipped' 'NoInstances' 'There is nothing in this tenant for this test to check.') })
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($i in $instances) {
        $suffix = [string]$i.Id
        # \z, not $: $ also matches before a final newline.
        if ($suffix -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z' -or -not $seen.Add($suffix)) {
            return [pscustomobject]($empty + @{ Rows = @(& $parentRow 'Error' 'InvalidInstanceId' "The instance source returned an invalid or repeated instance ID '$suffix'.") })
        }
    }

    $run = [System.Collections.Generic.List[object]]::new()
    $rows = [System.Collections.Generic.List[object]]::new()
    $planRows = @{}
    $copyRow = {
        $copy = [pscustomobject]@{}
        foreach ($prop in $PlanRow.PSObject.Properties) { $copy | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value }
        $copy
    }
    foreach ($i in $instances) {
        $instanceId = "$($test.Id).$($i.Id)"
        $reason = $null
        if (@($PlanRow.InstancePatterns).Count -gt 0 -and -not (Test-MtIdMatch -Id $instanceId -Pattern $PlanRow.InstancePatterns)) {
            $reason = @('NotSelected', 'Not in the list of test IDs to run.')
        } elseif ($Selection -and (Test-MtIdMatch -Id $instanceId -Pattern $Selection.ExcludeTestId)) {
            $reason = @('ExcludedById', "Excluded by ID.")
        } else {
            $setting = Get-MtTestSetting -RunConfig $RunConfig -Id $instanceId
            if ($setting -and $setting.PSObject.Properties['Enabled'] -and $setting.Enabled -eq $false) {
                $reason = @('DisabledByConfig', $(if ($setting.PSObject.Properties['Reason'] -and $setting.Reason) { [string]$setting.Reason } else { 'Disabled in the Maester config.' }))
            }
        }
        if ($reason) {
            $copy = [pscustomobject]@{}; foreach ($prop in $PlanRow.PSObject.Properties) { $copy | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value }
            $copy.Disposition = 'NotRun'; $copy.ReasonCode = $reason[0]; $copy.ReasonDetail = $reason[1]
            $rows.Add((ConvertTo-MtNativeRow -PlanRow $copy -Instance $i))
        } else {
            # A config row for this instance can set its own parameters and timeout. They apply over the
            # family's: a parameter the instance row does not name keeps the family's value.
            $own = if ($RunConfig.TestSettingsHash -and $RunConfig.TestSettingsHash.ContainsKey($instanceId)) { $RunConfig.TestSettingsHash[$instanceId] } else { $null }
            $ownParameters = if ($own -and $own.PSObject.Properties['Parameters']) { $own.Parameters } else { $null }
            $hasTimeout = $own -and $own.PSObject.Properties['TimeoutSeconds'] -and $null -ne $own.TimeoutSeconds
            if ($null -ne $ownParameters -or $hasTimeout) {
                $instanceRow = & $copyRow
                if ($null -ne $ownParameters) {
                    $configValues = @{}
                    $overrideValues = @{}
                    foreach ($e in @($PlanRow.EffectiveParameters)) {
                        if ($e.Source -eq 'Config') { $configValues[$e.Name] = $e.Value }
                        elseif ($e.Source -eq 'Parameter') { $overrideValues[$e.Name] = $e.Value }
                    }
                    $ownNames = if ($ownParameters -is [System.Collections.IDictionary]) { @($ownParameters.Keys) } else { @($ownParameters.PSObject.Properties.Name) }
                    # The family's values use the current names, so a value set here by an earlier name replaces the family's.
                    foreach ($p in @($test.Parameters | Where-Object { @($_.Aliases | Where-Object { $_ -in $ownNames }) })) { $configValues.Remove($p.Name) }
                    foreach ($k in $ownNames) { $configValues[[string]$k] = $ownParameters.$k }
                    $binding = ConvertTo-MtTestParameter -Test $test -ConfigValue $configValues -Override $overrideValues -GlobalSetting $RunConfig.GlobalSettings
                    $instanceRow.EffectiveParameters = $binding.Effective
                    if ($binding.Error) {
                        $instanceRow.Disposition = 'Error'; $instanceRow.ReasonCode = 'InvalidConfiguration'; $instanceRow.ReasonDetail = $binding.Error
                        $rows.Add((ConvertTo-MtNativeRow -PlanRow $instanceRow -Instance $i))
                        continue
                    }
                    $instanceRow.Parameters = $binding.Bound
                }
                # 0 turns the timeout off for this instance.
                if ($hasTimeout) { $instanceRow.TimeoutSeconds = [int]$own.TimeoutSeconds }
                $planRows[[string]$i.Id] = $instanceRow
            }
            $run.Add($i)
        }
    }
    [pscustomobject]@{ Instances = $run.ToArray(); Rows = $rows.ToArray(); PlanRows = $planRows }
}

function Get-MtNativeTestMarkdown {
    <#
    .SYNOPSIS
    Returns the Description and Result template of a native test from its .md file or the module's bundle.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [object] $Test
    )

    $content = $null
    if ($Test.MarkdownPath -and (Test-Path -LiteralPath $Test.MarkdownPath)) {
        $content = Get-Content -LiteralPath $Test.MarkdownPath -Raw
    } elseif ($Test.Id) {
        if ($null -eq $script:__MtNativeMarkdownBundle) {
            $bundleFile = Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'Maester.TestMetadata.json'
            $script:__MtNativeMarkdownBundle = if (Test-Path -LiteralPath $bundleFile) { Get-Content -LiteralPath $bundleFile -Raw | ConvertFrom-Json } else { $false }
        }
        if ($script:__MtNativeMarkdownBundle -and $script:__MtNativeMarkdownBundle.PSObject.Properties[$Test.Id]) {
            $entry = $script:__MtNativeMarkdownBundle.($Test.Id)
            return [pscustomobject]@{ Description = $entry.Description; Result = $entry.Result }
        }
    }
    if (-not $content) { return $null }
    $parts = $content -split '<!--- Results --->', 2
    [pscustomobject]@{ Description = $parts[0]; Result = if ($parts.Count -gt 1) { $parts[1] } else { $null } }
}

function ConvertTo-MtNativeRow {
    <#
    .SYNOPSIS
    Builds the result row of a native test from its plan row and, when it ran, the engine's result.

    .DESCRIPTION
    Applies the test contract (design section 5.2), in this order: -SkippedBecause Error; -Investigate;
    any other skip; an uncaught error; the returned value. The row has every 2.x field (Index is set
    later), the 3.0 fields Source, Suite, Format, ReasonCode, ReasonDetail, ParentId, InstanceId,
    Parameters, Diagnostics and Package, and the test's attributes (test attribute design, section 3): Product (the
    key), RelatedProduct, Feature, Area, ResourceType, UserImpact, ImplementationCost, Mitre, Control,
    Lifecycle, ReplacedBy, Service, License and Permission. An attribute the test does not declare is null
    or an empty list, never left out. Tag holds the tags the author wrote, plus the instance's own.

    Benchmark is the requirement of a published benchmark that the test implements: the first Control of the
    test that names a requirement of a framework file (test attribute design, section 6), or null. Control
    then also holds the Related references of the requirements it names, after the test's own. A family
    instance that sets its own Control gets its own Benchmark (Get-MtInstanceAttribute).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [object] $PlanRow,
        [Parameter()] [AllowNull()] [object] $RunResult,
        [Parameter()] [AllowNull()] [object] $Instance,
        [Parameter()] [switch] $ForeignModuleLoaded
    )

    $test = $PlanRow.Test
    $isInstance = $null -ne $Instance
    $id = if ($isInstance) { "$($test.Id).$($Instance.Id)" } else { $test.Id }
    $markdown = Get-MtNativeTestMarkdown -Test $test
    $detail = if ($RunResult -and $__MtSession.TestResultDetail.ContainsKey($id)) { $__MtSession.TestResultDetail[$id] } else { $null }

    # Title: the instance's, else the helper's -TestTitle for a family instance, else the attribute's.
    $title = $test.Title
    if ($isInstance) {
        $instanceTitle = Get-MtInstanceValue -Instance $Instance -Name 'Title'
        if ($instanceTitle) { $title = [string]$instanceTitle }
        elseif ($detail -and $detail.TestTitle) { $title = [string]$detail.TestTitle -replace "^$([regex]::Escape($id)):\s*", '' }
    }

    # Severity: config row (instance, then parent), the instance's, the attribute's, then the helper's.
    $setting = if ($__MtSession.MaesterConfig) { Get-MtTestSetting -RunConfig $__MtSession.MaesterConfig -Id $id -ParentId $(if ($isInstance) { $test.Id } else { $null }) } else { $null }
    $severity = if ($setting -and $setting.PSObject.Properties['Severity'] -and $setting.Severity) { [string]$setting.Severity }
    elseif ($isInstance -and (Get-MtInstanceValue -Instance $Instance -Name 'Severity')) { [string](Get-MtInstanceValue -Instance $Instance -Name 'Severity') }
    elseif ($test.Severity) { [string]$test.Severity }
    elseif ($detail -and $detail.Severity) { [string]$detail.Severity }
    else { '' }

    # Authored tags only: no suite tags, no test ID, no flags.
    $tags = @($test.Tag | Where-Object { $_ })
    $instanceTag = if ($isInstance) { Get-MtInstanceValue -Instance $Instance -Name 'Tag' } else { $null }
    if ($instanceTag) { $tags = @($tags + @($instanceTag) | Select-Object -Unique) }

    $result = $PlanRow.Disposition
    $reasonCode = $PlanRow.ReasonCode
    $reasonDetail = $PlanRow.ReasonDetail
    $errorRecords = @()
    $diagnostics = @()
    $duration = [timespan]::Zero

    if ($RunResult) {
        $duration = $RunResult.Duration
        $diagnostics = @(@($RunResult.Warnings | ForEach-Object { "WARNING: $($_.Message)" }) + @($RunResult.Errors | ForEach-Object { "ERROR: $($_.Exception.Message)" }))
        $status = [string]$RunResult.Status
        $kind = [string]$RunResult.ReturnKind
        $skipCode = if ($detail) { [string]$detail.TestSkipped } else { $null }
        if ($RunResult.TerminatingError) { $errorRecords = @($RunResult.TerminatingError) }

        if ($ForeignModuleLoaded) {
            $result = 'Error'; $reasonCode = 'ForeignModuleLoaded'
            $reasonDetail = 'Another version of Maester was loaded while this test ran, so its result cannot be trusted.'
        } elseif ($skipCode -eq 'Error') {
            $result = 'Error'; $reasonCode = 'TestError'; $reasonDetail = Get-MtFirstLine $detail.SkippedReason
        } elseif ($detail -and $detail.TestInvestigate) {
            $result = 'Investigate'; $reasonCode = $null; $reasonDetail = $null
        } elseif ($status -eq 'Skipped' -or $skipCode) {
            $result = 'Skipped'
            $reasonCode = if ($skipCode -eq 'NotApplicable') { 'NotApplicable' } else { 'TestSkipped' }
            $reasonDetail = if ($detail) { [string]$detail.SkippedReason } else { $RunResult.Reason }
        } elseif ($status -eq 'Error') {
            $result = 'Error'
            $reasonCode = if ($RunResult.IsParameterBindingError) { 'InvalidConfiguration' } else { 'TestError' }
            $reasonDetail = $RunResult.Reason
        } elseif ($status -in 'Aborted', 'Cancelled', 'NotRun') {
            $result = 'Error'; $reasonCode = 'TestError'; $reasonDetail = $RunResult.Reason
        } elseif ($status -eq 'Timeout') {
            $result = 'Error'; $reasonCode = 'Timeout'; $reasonDetail = $RunResult.Reason
        } else {
            switch ($kind) {
                'True' { $result = 'Passed'; $reasonCode = $null; $reasonDetail = $null }
                'False' { $result = 'Failed'; $reasonCode = $null; $reasonDetail = $null }
                'Null' {
                    $result = 'Skipped'; $reasonCode = 'NoResult'
                    $reasonDetail = if ($test.PSObject.Properties['NoResultReason'] -and $test.NoResultReason) { $test.NoResultReason } else { 'The test returned no result.' }
                }
                default {
                    $result = 'Error'; $reasonCode = 'InvalidReturn'
                    $reasonDetail = if ($kind -eq 'Multiple') { 'The test returned more than one value; it must return $true or $false.' } else { "The test returned $($RunResult.ReturnValue.GetType().Name); it must return `$true or `$false." }
                }
            }
        }
        $__MtSession.NativeReturnValue[$id] = $kind
    }

    # Rows the engine produced without a recorded detail still carry the 2.x text fields.
    if (-not $detail) {
        $description = if ($markdown) { $markdown.Description } else { 'This test was not run.' }
        $detail = switch ($result) {
            'NotRun' { @{ TestTitle = $null; TestDescription = $description; TestResult = 'This test was not run.'; TestSkipped = $null; SkippedReason = $null; TestInvestigate = $false; Severity = $null; Service = $null } }
            'Skipped' { @{ TestTitle = $null; TestDescription = $description; TestResult = "Skipped. $reasonDetail"; TestSkipped = $PlanRow.LegacySkipCode; SkippedReason = $reasonDetail; TestInvestigate = $false; Severity = $null; Service = $null } }
            'Error' {
                $errorText = if ($RunResult -and $RunResult.TerminatingError) { ($RunResult.TerminatingError | Out-String).Trim() } else { $reasonDetail }
                $reason = "An error occurred while running the test. ⚠️`n`n" + '```' + "`n`n$errorText`n`n" + '```' + "`n`n"
                @{ TestTitle = $null; TestDescription = $description; TestResult = "Error. $reason"; TestSkipped = $null; SkippedReason = $reason; TestInvestigate = $false; Severity = $null; Service = $null }
            }
            default { $null }
        }
    }
    if ($detail -is [hashtable]) { $detail = [pscustomobject]$detail }

    $file = if ($test.BuiltIn -and $test.File) { ConvertTo-MtRepositoryPath -Path $test.File } else { $test.File }

    $row = [ordered]@{
        Index           = 0
        Id              = $id
        Title           = $title
        Name            = "${id}: $title"
        HelpUrl         = $test.HelpUrl
        Severity        = $severity
        Tag             = $tags
        Result          = $result
        ScriptBlock     = ''
        ScriptBlockFile = $file
        ErrorRecord     = $errorRecords
        Block           = $test.Block
        Product         = $test.Product
        Duration        = $duration.ToString('hh\:mm\:ss\.fff')
        ResultDetail    = $detail
        Source          = $test.Source
        Suite           = $test.Suite
        Format          = 'Native'
        ReasonCode      = $reasonCode
        ReasonDetail    = $reasonDetail
        ParentId        = if ($isInstance -or $test.InstanceSource) { $test.Id } else { $null }
        InstanceId      = if ($isInstance) { $id } else { $null }
        Parameters      = @($PlanRow.EffectiveParameters)
        # Settings the test read with Get-MtSetting while it ran, itself or through a helper. A setting it
        # receives as a bound parameter is in Parameters instead.
        SettingsRead    = [string[]]@(if ($RunResult -and $__MtSession.SettingRead -and $__MtSession.SettingRead.ContainsKey($id)) { $__MtSession.SettingRead[$id] | Sort-Object })
        Diagnostics     = $diagnostics
        # The pack a test comes from (Maester Packs design, section 5.5); null for every other test.
        Package         = if ($test.PSObject.Properties['Package']) { $test.Package } else { $null }
        # Facts a family instance adds about itself, such as the pillar of a Zero Trust Assessment result.
        Fields          = if ($isInstance) { ConvertTo-MtInstanceField (Get-MtInstanceValue -Instance $Instance -Name 'Fields') } else { $null }
        # The test whose function a benchmark shim returns: the two report the same setting.
        ShimOf          = if ($test.PSObject.Properties['ShimOf']) { $test.ShimOf } else { $null }
    }
    $attributes = Get-MtRowAttribute -Test $test
    foreach ($name in $attributes.Keys) { $row[$name] = $attributes[$name] }
    # A family instance can say what it is about when that differs from its family: a Zero Trust Assessment
    # result is about Entra ID, Intune or Exchange, though the family is one test.
    if ($isInstance) {
        $own = Get-MtInstanceAttribute -Instance $Instance -Product $row.Product -RelatedProduct $row.RelatedProduct -Framework $(if (Get-MtInstanceValue -Instance $Instance -Name 'Control') { Get-MtTestFrameworkIndex -Test $test })
        foreach ($name in $own.Keys) { $row[$name] = $own[$name] }
    }
    [pscustomobject]$row
}

function Get-MtInstanceAttribute {
    <#
    .SYNOPSIS
    Returns the attribute values a family instance sets for itself, checked against the taxonomy.

    .DESCRIPTION
    An instance may set Product, RelatedProduct, Feature, Area, UserImpact, ImplementationCost, Mitre and Control. Only
    values the taxonomy knows are returned: a product key or alias (as its key), a feature of that product, an
    area key, Low, Medium or High, and ATT&CK techniques of the pinned release. A value that does not pass is left
    out, so the row keeps its family's value. A Feature is checked against the instance's Product when it sets
    one, else against the family's.

    When the instance moves the row to another product, the family's Feature belongs to the old product: it is
    cleared unless the instance sets a feature of its own, and the new product is taken off the family's
    RelatedProduct. Mitre follows the list rules of a built-in test: None only on its own, at most five
    techniques, no repeats.

    Control names the requirements the instance implements, as a test's Control does: one value or a list of
    <framework-key>:<requirement-id>, for example cisa-scuba:MS.AAD.3.1. The values are resolved against
    -Framework (Resolve-MtTestBenchmark), so the row gets its own Benchmark and the Related references of the
    requirements are added to its Control. A value that is not written <framework-key>:<id>, or that names a
    framework of the index and a requirement its file does not have, is left out. When none is left, the row
    keeps its family's Control and Benchmark; otherwise the instance's values replace the family's.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()] [AllowNull()] [object] $Instance,
        # The family's product, used to check a Feature when the instance sets none.
        [Parameter()] [AllowNull()] [AllowEmptyString()] [string] $Product,
        # The family's related products, kept (less the new product) when the instance changes product.
        [Parameter()] [AllowNull()] [string[]] $RelatedProduct,
        # The frameworks a Control can refer to (Get-MtTestFrameworkIndex). Without it an instance's Control is ignored.
        [Parameter()] [AllowNull()] [object] $Framework
    )

    $values = [ordered]@{}
    if ($null -eq $Instance) { return $values }
    $taxonomy = Get-MtTaxonomy

    $productKey = Resolve-MtProductKey -Name ([string](Get-MtInstanceValue -Instance $Instance -Name 'Product')) -Taxonomy $taxonomy
    $productChanged = $productKey -and $productKey -ne $Product
    if ($productKey) { $values.Product = $productKey; $Product = $productKey }

    $related = @(@(Get-MtInstanceValue -Instance $Instance -Name 'RelatedProduct') | Where-Object { $_ } |
            ForEach-Object { Resolve-MtProductKey -Name ([string]$_) -Taxonomy $taxonomy } | Where-Object { $_ -and $_ -ne $Product } | Select-Object -Unique)
    if ($related.Count) { $values.RelatedProduct = [string[]]$related }
    elseif ($productChanged -and $RelatedProduct -contains $Product) { $values.RelatedProduct = [string[]]@($RelatedProduct | Where-Object { $_ -ne $Product }) }

    $feature = [string](Get-MtInstanceValue -Instance $Instance -Name 'Feature')
    $features = $null
    if ($feature -and $Product -and $taxonomy.Lookup.Feature.TryGetValue($Product, [ref] $features) -and $features.ContainsKey($feature)) {
        $values.Feature = [string]$features[$feature].Key
    } elseif ($productChanged) {
        $values.Feature = $null
    }

    $area = [string](Get-MtInstanceValue -Instance $Instance -Name 'Area')
    if ($area -and $taxonomy.Lookup.Area.ContainsKey($area)) { $values.Area = [string]$taxonomy.Lookup.Area[$area].Key }

    foreach ($name in 'UserImpact', 'ImplementationCost') {
        $value = [string](Get-MtInstanceValue -Instance $Instance -Name $name)
        if ($value -in 'Low', 'Medium', 'High') { $values[$name] = (Get-Culture).TextInfo.ToTitleCase($value.ToLowerInvariant()) }
    }

    $mitre = @(@(Get-MtInstanceValue -Instance $Instance -Name 'Mitre') | Where-Object { $_ } | ForEach-Object { [string]$_ })
    if ($mitre.Count) {
        $techniques = @($mitre | Where-Object { $_ -ne 'None' -and -not (Get-MtAttackTechniqueProblem -Mitre $_) } | Select-Object -Unique)
        if ($techniques.Count) { $values.Mitre = [string[]]@($techniques | Select-Object -First 5) }
        elseif ($mitre -contains 'None') { $values.Mitre = [string[]]@('None') }
    }

    $control = @(@(Get-MtInstanceValue -Instance $Instance -Name 'Control') | Where-Object { $_ -is [string] -and $_ } | ForEach-Object {
            # The framework key is lowercase, as Read-MtNativeTest writes a test's.
            $key, $id = $_.Trim() -split ':', 2
            if ($id) { "$($key.ToLowerInvariant()):$id" }
        } | Where-Object { $_ -cmatch (Get-MtTestSchema).Properties.Control.Pattern } | Select-Object -Unique)
    if ($control.Count -and $Framework) {
        $resolved = Resolve-MtTestBenchmark -Control $control -Index $Framework
        $unknown = @($resolved.Unresolved | ForEach-Object { $_.Reference })
        $known = @($control | Where-Object { $_ -cnotin $unknown })
        if ($known.Count) {
            $values.Control = [string[]]@(@($known) + @($resolved.Related) | Where-Object { $_ } | Select-Object -Unique)
            $values.Benchmark = $resolved.Benchmark
        }
    }
    $values
}

function ConvertTo-MtInstanceField {
    <#
    .SYNOPSIS
    Returns the Fields of a family instance as an object of names to strings or string arrays, or $null.

    .DESCRIPTION
    An instance source may return Fields as a hashtable or an object. Only values a report can show are kept:
    a string, a number, a boolean or an array of those, written as text. Anything else, and an empty value,
    is left out, so an instance cannot carry its raw data into the result through Fields.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)] [AllowNull()] [object] $Fields
    )

    if ($null -eq $Fields) { return $null }
    $pairs = if ($Fields -is [System.Collections.IDictionary]) { @($Fields.GetEnumerator() | ForEach-Object { [pscustomobject]@{ Name = [string]$_.Key; Value = $_.Value } }) }
    else { @($Fields.PSObject.Properties | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Value = $_.Value } }) }
    $simple = { param($v) $v -is [string] -or $v -is [bool] -or $v -is [int] -or $v -is [long] -or $v -is [double] -or $v -is [decimal] }
    $out = [ordered]@{}
    foreach ($pair in $pairs) {
        if (-not $pair.Name) { continue }
        $value = $pair.Value
        if ($value -is [System.Collections.IEnumerable] -and $value -isnot [string]) {
            $items = @($value | Where-Object { $null -ne $_ -and (& $simple $_) -and "$_" -ne '' } | ForEach-Object { [string]$_ })
            if ($items.Count -gt 0) { $out[$pair.Name] = $items }
        } elseif ($null -ne $value -and (& $simple $value) -and "$value" -ne '') {
            $out[$pair.Name] = [string]$value
        }
    }
    if ($out.Count -eq 0) { return $null }
    [pscustomobject]$out
}

function Get-MtRowAttribute {
    <#
    .SYNOPSIS
    Returns the attribute fields of a result row (test attribute design, section 3) for a native test.

    .DESCRIPTION
    RelatedProduct, Feature, Area, ResourceType, UserImpact, ImplementationCost, Mitre, Control, Lifecycle,
    ReplacedBy, Service, License and Permission, in that order, then Benchmark (test attribute design,
    section 6), which is null unless a Control of the test names a requirement of a framework. Without -Test
    every field is null, which is what a Pester-format row carries.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()] [AllowNull()] [object] $Test
    )

    $fields = [ordered]@{}
    foreach ($name in 'RelatedProduct', 'Feature', 'Area', 'ResourceType', 'UserImpact', 'ImplementationCost', 'Mitre', 'Control', 'Lifecycle', 'ReplacedBy', 'Service', 'License', 'Permission') {
        if (-not $Test) { $fields[$name] = $null; continue }
        $property = $Test.PSObject.Properties[$name]
        $fields[$name] = if ($name -in 'RelatedProduct', 'Mitre', 'Control', 'Service', 'License', 'Permission') {
            , [string[]]@($(if ($property) { $property.Value }) | Where-Object { $_ })
        } elseif ($property -and $property.Value) { [string]$property.Value } else { $null }
    }
    $benchmark = if ($Test) { $Test.PSObject.Properties['Benchmark'] }
    $fields['Benchmark'] = if ($benchmark -and $benchmark.Value) { $benchmark.Value } else { $null }
    $fields
}

function Get-MtProductLane {
    <#
    .SYNOPSIS
    Returns the console lane of a test: the display name of its Product, the value as written when the
    taxonomy registry does not know it, or Other.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()] [AllowNull()] [AllowEmptyString()] [string] $Product
    )
    if (-not $Product) { return 'Other' }
    Get-MtProductName -Product $Product
}

function ConvertTo-MtRepositoryPath {
    <#
    .SYNOPSIS
    Returns a built-in test's path relative to the repository (tests/...), as results record it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [string] $Path)
    if (-not [System.IO.Path]::IsPathRooted($Path)) { return $Path -replace '\\', '/' }
    $root = [System.IO.Path]::GetFullPath((Get-MtMaesterTestFolderPath)).TrimEnd([System.IO.Path]::DirectorySeparatorChar)
    if ($Path.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
        return 'tests/' + ($Path.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/')
    }
    $Path
}

function Get-MtFirstLine {
    <#
    .SYNOPSIS
    Returns the first meaningful line of a message (skipping the generic error preamble and code fences).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()] [AllowNull()] [AllowEmptyString()] [string] $Text)
    if (-not $Text) { return $null }
    # A lone carriage return is a line break too.
    $lines = $Text -split "`r`n|`r|`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne '```' -and $_ -notlike 'An error occurred while running the test*' }
    $lines | Select-Object -First 1
}

function Write-MtNativeResultLine {
    <#
    .SYNOPSIS
    Writes the one-line console result of a finished native test (design section 5.4).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object] $Row,
        [Parameter()] [AllowNull()] [pscustomobject] $Console
    )
    if (-not $Console) { $Console = Get-MtConsoleMode }
    $style = switch ($Row.Result) { 'Passed' { 'Passed' } 'Failed' { 'Failed' } 'Error' { 'Error' } 'Investigate' { 'Investigate' } default { 'Dim' } }
    $label = Format-MtResultLabel -Result $Row.Result -Console $Console
    $duration = try { Format-MtDuration ([timespan]::Parse($Row.Duration, [cultureinfo]::InvariantCulture)) } catch { $Row.Duration }
    # Titles and reasons can carry tenant data and, in custom tests, anything: they must stay one line and
    # must not be read as a command by a CI system.
    $id = ConvertTo-MtConsoleSafeText ([string]$Row.Id) -Console $Console
    $title = ConvertTo-MtConsoleSafeText ([string]$Row.Title) -Console $Console
    $line = "$(Format-MtConsoleText $label -Style $style -Console $Console) ${id}: $title $(Format-MtConsoleText "($duration)" -Style Dim -Console $Console)"
    if ($Row.Result -in 'Failed', 'Error' -and $Row.ReasonDetail) { $line += " - $(ConvertTo-MtConsoleSafeText (Get-MtFirstLine $Row.ReasonDetail) -Console $Console)" }
    Write-MtConsoleLine $line
}

function ConvertTo-MtConsoleSafeText {
    <#
    .SYNOPSIS
    Makes text from a test (ID, title, reason) safe to write as part of one console line.

    .DESCRIPTION
    Control characters, which include line breaks and the escape character, become spaces. In a CI log the
    markers that GitHub Actions ('::' at the start of a line) and Azure Pipelines ('##vso[', '##[' anywhere)
    read as commands are broken up, so text from a tenant or a custom test cannot issue one.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)] [AllowNull()] [AllowEmptyString()] [string] $Text,
        [Parameter()] [AllowNull()] [pscustomobject] $Console
    )
    if (-not $Text) { return '' }
    $safe = [regex]::Replace($Text, '[\p{Cc}\u2028\u2029]+', ' ').Trim()
    if ($Console -and $Console.CI) {
        $safe = $safe.Replace('##vso[', '## vso[').Replace('##[', '## [')
        $safe = [regex]::Replace($safe, '^::', ': :')
    }
    $safe
}
