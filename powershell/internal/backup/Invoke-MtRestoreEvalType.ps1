function Invoke-MtRestoreEvalType {
    <#
    .SYNOPSIS
    Internal: Runs the live restore evals (L1 to L5) for one recipe type in a test tenant.

    .DESCRIPTION
    Creates a test object named MaesterRestoreEval-<type>-<run> from the recipe's eval.create body, backs it up into
    the eval's own store, then changes, deletes and restores it with New-MtRestorePlan and Invoke-MtRestore:

    - L1 round trip, update: the eval.change PATCH is undone by a restore, and the read-back equals the backup.
    - L2 round trip, undelete and recreate: the deleted object is brought back from the recycle bin with its id, then
      deleted for good and recreated with a new id; the read-back equals the backup.
    - L3 idempotent: a plan made after each restore writes nothing.
    - L4 children: a user added to eval.child before the backup and removed after it is added back.
    - L5 clean up: every test object is deleted and emptied from the recycle bin, and every other object of the type
      has the same content as before the run.

    Before each restore the plan's request bodies are checked against the recipe's eval.never rules. Returns the result
    and, for mock data, what the tenant looked like before each restore and the writes the restore sent.

    .EXAMPLE
    Invoke-MtRestoreEvalType -Type entra/group -RunId 20261227T090000Z -StorePath ./eval/store -TenantId $tenantId

    Runs the live evals for groups.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        # The recipe's type.
        [Parameter(Mandatory)]
        [string] $Type,

        # The run's id, part of the test object's name.
        [Parameter(Mandatory)]
        [string] $RunId,

        # The eval's own backup store.
        [Parameter(Mandatory)]
        [string] $StorePath,

        # The test tenant.
        [Parameter(Mandatory)]
        [string] $TenantId,

        # How long a restore reads back an object until it matches.
        [Parameter()]
        [int] $VerifySeconds = 60
    )

    $recipe = (Get-MtRestoreRecipe)[$Type]
    $entry = Get-MtBackupCatalogue -Type $Type
    $eval = $recipe.Eval
    $api = [string]$recipe.ApiVersion
    $name = [Maester.Engine.Backup.Restore.MtRestoreEval]::NameFor($Type, $RunId, $eval.NameLength)
    $evals = [System.Collections.Generic.List[object]]::new()
    $captures = [System.Collections.Generic.List[object]]::new()
    $created = [System.Collections.Generic.List[string]]::new()
    $users = [System.Collections.Generic.List[string]]::new()
    $groups = [System.Collections.Generic.List[string]]::new()
    $parents = [System.Collections.Generic.List[string]]::new()
    $parentObjects = [System.Collections.Generic.List[object]]::new()
    $collection = $null
    $collectionItem = $null
    $started = [datetime]::UtcNow
    $failure = $null
    $before = $null
    $key = $null
    $backupJson = $null
    $volatile = [string[]]@($entry.volatile)
    $quiet = @{ Confirm = $false; InformationAction = 'SilentlyContinue'; WarningAction = 'SilentlyContinue' }

    $addEval = {
        param([string] $Id, [string] $Title, [string] $Result, [string] $Detail, [string[]] $Differences)
        $evals.Add([pscustomobject]@{ Id = $Id; Title = $Title; Result = $Result; Detail = $Detail; Differences = @($Differences | Where-Object { $_ }) })
    }

    # Reads the object until the test says it is as expected in three reads in a row, or the time is up; returns the
    # last read, and sets $read.Settled to whether the three reads agreed. Graph's replicas can answer with the state
    # before a write for a few seconds after it, so one read that shows the write does not mean the next one will.
    $read = @{ Settled = $false }
    $readUntil = {
        param([string] $ObjectKey, [scriptblock] $Until, [int] $Seconds = $VerifySeconds)
        $deadline = [datetime]::UtcNow.AddSeconds($Seconds)
        $inRow = 0
        $read.Settled = $false
        while ($true) {
            $json = Read-MtRestoreLiveObject -Entry $entry -Key $ObjectKey
            $inRow = if (& $Until $json) { $inRow + 1 } else { 0 }
            # A read after the time is up does not count, even if it is the third that agrees.
            if ([datetime]::UtcNow -gt $deadline) { return $json }
            if ($inRow -ge 3) { $read.Settled = $true; return $json }
            Start-Sleep -Seconds 2
        }
    }
    $isRestored = { param($json) @(& $differences $json).Count -eq 0 }
    # A restore passes only when the object read back equal three times in a row.
    $restoredDiff = {
        param([string] $ObjectKey)
        $diff = @(& $differences (& $readUntil $ObjectKey $isRestored))
        if (-not $diff.Count -and -not $read.Settled) { $diff = @("(it read back as restored, but not three times in a row within $VerifySeconds seconds)") }
        $diff
    }

    $differences = {
        param([string] $Live)
        if (-not $Live) { return @('(the object is not in the tenant)') }
        @([Maester.Engine.Backup.Restore.MtRestoreCompare]::Differences($backupJson, $Live, $recipe, $volatile, $null, $false))
    }

    # Plans a restore of the object, refuses a plan that breaks the recipe's eval.never rules, runs it, and keeps what
    # the tenant looked like before and the writes the restore sent.
    $restore = {
        param([string] $Scenario, [string] $EvalId, [string] $Description, [hashtable] $LiveState)
        $rows = @(New-MtRestorePlan -Path $StorePath -Type $Type -Key $key @quiet 6>$null)
        foreach ($request in @($rows | ForEach-Object { $_.Requests })) {
            $broken = @($eval.Violations([string]$request.Body))
            if ($broken.Count) { throw "Refusing to run a plan for $Type that sends $($broken[0])" }
        }
        $writes = @($rows | Where-Object { $_.Action -in 'update', 'create', 'undelete', 'children', 'remove' })
        $results = @()
        $from = $script:MtRestoreEvalTranscript.Count
        if ($writes.Count) {
            $results = @(Invoke-MtRestore -Path $StorePath -PlanId $rows[0].PlanId -VerifySeconds $VerifySeconds @quiet 6>$null)
        }
        $sent = @($script:MtRestoreEvalTranscript | Select-Object -Skip $from)
        $captures.Add([pscustomobject]@{
                Name = $Scenario; Eval = $EvalId; Description = $Description; Key = $key; Backup = $backupJson
                Live = $LiveState; Rows = $rows; Results = $results; Writes = $sent; Users = @($users); Groups = @($groups); Parents = @($parentObjects)
            })
        return [pscustomobject]@{ Rows = $rows; Results = $results }
    }

    $failedSteps = {
        param($Run)
        @($Run.Results | Where-Object { $_.Status -notin 'verified', 'done', 'noChange' } | ForEach-Object { "$($_.Action) $($_.Status): $($_.Message)" })
    }

    $planWrites = {
        @(New-MtRestorePlan -Path $StorePath -Type $Type -Key $key @quiet 6>$null | Where-Object { $_.Action -ne 'noChange' } |
                ForEach-Object { "$($_.Action) $($_.Reason)".Trim() })
    }

    try {
        # Remove what an earlier run left behind, then note every other object of the type. Only objects of a run that
        # started more than two hours ago: in a shared test tenant, a newer one may belong to someone's run in progress.
        $inventory = Get-MtRestoreEvalInventory -Entry $entry -Recipe $recipe
        foreach ($leftover in $inventory.Eval) {
            $leftoverStarted = [datetime]::MinValue
            $stamp = [regex]::Match([string]$leftover.DisplayName, '(\d{8}T\d{6}Z)')
            $parsed = $stamp.Success -and [datetime]::TryParseExact($stamp.Value, 'yyyyMMddTHHmmssZ', [cultureinfo]::InvariantCulture,
                [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref]$leftoverStarted)
            if (-not $parsed -or $leftoverStarted -gt [datetime]::UtcNow.AddHours(-2)) {
                Write-Verbose "Leaving $($leftover.DisplayName): its run started less than two hours ago, or its name does not say when, so it may still be going."
                continue
            }
            $null = Remove-MtRestoreEvalObject -Recipe $recipe -Key $leftover.Id -Confirm:$false
        }
        $before = (Get-MtRestoreEvalInventory -Entry $entry -Recipe $recipe).Others

        # The empty security group an eval collection (an Intune policy's assignments) points at: no user or device is
        # in it, so the test object reaches nobody.
        if ($eval.Collection) {
            $collection = @($recipe.Collections | Where-Object Property -EQ $eval.Collection.Property)[0]
            $groupName = "$([Maester.Engine.Backup.Restore.MtRestoreEval]::Prefix)group-$RunId"
            $groupBody = [ordered]@{ displayName = $groupName; mailNickname = ($groupName -replace '[^A-Za-z0-9]', ''); mailEnabled = $false; securityEnabled = $true
                description = 'Created by Invoke-MtRestoreEval to test restores. Safe to delete.' } | ConvertTo-Json -Compress
            $groupResponse = Send-MtRestoreRequest -Method POST -Path '/groups' -Body $groupBody -ApiVersion 'v1.0'
            if ($groupResponse.Status -lt 200 -or $groupResponse.Status -ge 300) { throw "Could not create the test group: Graph answered $($groupResponse.Status) $([Maester.Engine.Backup.Restore.MtRestoreRunner]::ErrorMessage($groupResponse.Body))" }
            $groups.Add([string]($groupResponse.Body | ConvertFrom-Json).id)
            # A new group can take a while to reach every directory replica; a restore planned before then would find
            # the reference missing. Wait for three reads in a row.
            $seen = 0
            $until = [datetime]::UtcNow.AddSeconds($VerifySeconds)
            while ($seen -lt 3 -and [datetime]::UtcNow -lt $until) {
                try { $null = Invoke-MtGraphTransport -Method GET -Uri "v1.0/groups/$([uri]::EscapeDataString($groups[0]))?`$select=id" -OutputType Json; $seen++ } catch { $seen = 0 }
                if ($seen -lt 3) { Start-Sleep -Seconds 2 }
            }
            $collectionItem = $eval.Collection.RenderItem($groups[0])
        }

        # The test object's parent (an Exchange rule's policy): a test object of that type, made with its own recipe's eval.
        $parentRef = $null
        if ($eval.Parent) {
            $parentRecipe = (Get-MtRestoreRecipe)[[string]$eval.Parent]
            if (-not $parentRecipe -or -not $parentRecipe.Eval) { throw "eval.parent names $($eval.Parent), which has no recipe with an eval to create a test object." }
            $parentName = [Maester.Engine.Backup.Restore.MtRestoreEval]::NameFor([string]$eval.Parent, $RunId, $parentRecipe.Eval.NameLength)
            $parentResponse = Send-MtRestoreRequest -Method $parentRecipe.CreateMethod -Path $parentRecipe.ListPath -Body $parentRecipe.Eval.RenderCreate($parentName) -ApiVersion ([string]$parentRecipe.ApiVersion)
            if ($parentResponse.Status -lt 200 -or $parentResponse.Status -ge 300) { throw "Could not create the test parent $($eval.Parent): the service answered $($parentResponse.Status) $([Maester.Engine.Backup.Restore.MtRestoreRunner]::ErrorMessage($parentResponse.Body))" }
            $parentRef = if ($parentRecipe.IsCmdlet) { $parentName } else { [string]($parentResponse.Body | ConvertFrom-Json).id }
            $parents.Add($parentRef)
            # Read it back (the service can take a moment), so the mock data holds the object the test object depends on.
            $parentEntry = Get-MtBackupCatalogue -Type ([string]$eval.Parent)
            $parentJson = $null
            $until = [datetime]::UtcNow.AddSeconds($VerifySeconds)
            do {
                $parentJson = Read-MtRestoreLiveObject -Entry $parentEntry -Key $parentRef
                if (-not $parentJson) { Start-Sleep -Seconds 2 }
            } while (-not $parentJson -and [datetime]::UtcNow -lt $until)
            if ($parentJson) { $parentObjects.Add([pscustomobject]@{ Type = [string]$eval.Parent; Key = $parentRef; Json = $parentJson }) }
        }
        $renderCreate = { param($n) $text = $eval.RenderCreate($n); if ($parentRef) { $text.Replace('{parent}', $parentRef) } else { $text } }

        # The test object, and the user it holds as a child. A cmdlet recipe creates it with its New- cmdlet, and its key
        # is the catalogue's key property (Identity) of the row New- returns.
        $response = Send-MtRestoreRequest -Method $recipe.CreateMethod -Path $recipe.ListPath -Body (& $renderCreate $name) -ApiVersion $api
        if ($response.Status -lt 200 -or $response.Status -ge 300) { throw "Could not create the test object: the service answered $($response.Status) $([Maester.Engine.Backup.Restore.MtRestoreRunner]::ErrorMessage($response.Body))" }
        $key = if ($recipe.IsCmdlet) {
            # New- answers with nothing over REST: the new object's Identity is the name it was given.
            $newRow = @(($response.Body | ConvertFrom-Json).value)[0]
            if ($newRow) { [string]$newRow.([string]$entry.key) } elseif ($recipe.Endpoint -ne 'teams') { $name } else {
                # Read it back for the key Teams gives it (Tag:<name>).
                $readBack = $null
                $until = [datetime]::UtcNow.AddSeconds($VerifySeconds)
                do {
                    $readBack = Read-MtRestoreLiveObject -Entry $entry -Key $name
                    if (-not $readBack) { Start-Sleep -Seconds 2 }
                } while (-not $readBack -and [datetime]::UtcNow -lt $until)
                $readKey = if ($readBack) { [string]($readBack | ConvertFrom-Json).([string]$entry.key) } else { '' }
                if ($readKey) { $readKey } else { $name }
            }
        } else { [string]($response.Body | ConvertFrom-Json).id }
        if ([string]::IsNullOrWhiteSpace($key)) { throw 'Graph created the test object but did not return its id; clean up finds it by its name.' }
        $created.Add($key)
        $child = if ($eval.Child) { @($recipe.Children | Where-Object Property -EQ $eval.Child)[0] } else { $null }
        if ($child) {
            $user = @((Invoke-MtGraphTransport -Method GET -Uri 'v1.0/users?$top=1&$select=id' -OutputType PSObject).value)[0]
            if (-not $user) { throw 'The tenant has no user to add to the test object.' }
            $users.Add([string]$user.id)
            $addPath = $child.AddPath.Replace('{id}', [uri]::EscapeDataString($key))
            $addBody = $child.AddBody.Replace('{ref}', [string]$user.id)
            # Graph can take a few seconds to find a new object.
            $deadline = [datetime]::UtcNow.AddSeconds($VerifySeconds)
            do {
                $added = Send-MtRestoreRequest -Method POST -Path $addPath -Body $addBody -ApiVersion $api
                if ($added.Status -lt 300) { break }
                Start-Sleep -Seconds 2
            } while ([datetime]::UtcNow -lt $deadline)
            if ($added.Status -ge 300) { throw "Could not add a user to the test object's $($child.Property): $($added.Status) $($added.Body)" }
        }
        $writeCollection = {
            param([string] $ItemsJson)
            $path = $collection.Path.Replace('{id}', [uri]::EscapeDataString($key))
            $body = '{"' + $collection.BodyProperty + '":' + $ItemsJson + '}'
            # Graph can take a few seconds to find a new object or group.
            $deadline = [datetime]::UtcNow.AddSeconds($VerifySeconds)
            do {
                $answer = Send-MtRestoreRequest -Method $collection.Method -Path $path -Body $body -ApiVersion $api
                if ($answer.Status -lt 300) { break }
                Start-Sleep -Seconds 2
            } while ([datetime]::UtcNow -lt $deadline)
            if ($answer.Status -ge 300) { throw "Could not write the test object's $($collection.Property): $($answer.Status) $([Maester.Engine.Backup.Restore.MtRestoreRunner]::ErrorMessage($answer.Body))" }
        }
        if ($collection) { & $writeCollection "[$collectionItem]" }
        $hasChild = { param($json) $json -and (-not $child -or ([string]$json).Contains([string]$users[0])) -and (-not $collection -or ([string]$json).Contains([string]$groups[0])) }
        $backupJson = & $readUntil $key $hasChild
        if (-not (& $hasChild $backupJson)) { throw 'Graph did not show the new test object in time.' }
        $null = Write-MtRestoreEvalSnapshot -Path $StorePath -TenantId $TenantId -Object @(@{ type = $Type; key = $key; json = $backupJson }) -Confirm:$false

        # R1: nothing changed, nothing planned.
        $null = & $restore 'live-r1-no-change' 'R1' 'Backed up and not changed: the plan writes nothing.' @{ objects = @($backupJson) }

        # L1: change a property and restore it.
        $changeBody = $eval.RenderChange($name)
        if ($parentRef) { $changeBody = $changeBody.Replace('{parent}', $parentRef) }
        if ($recipe.IsCmdlet) {
            $changeNode = [System.Text.Json.Nodes.JsonNode]::Parse($changeBody)
            $changeNode[$recipe.IdentityParameter] = $key
            $changeBody = $changeNode.ToJsonString()
        }
        $change = Send-MtRestoreRequest -Method $recipe.UpdateMethod.Replace('PUT', 'PATCH') -Path $recipe.PathFor($key) -Body $changeBody -ApiVersion $api
        if ($change.Status -ge 300) { throw "Could not change the test object: $($change.Status) $($change.Body)" }
        $changed = & $readUntil $key { param($json) @(& $differences $json).Count -gt 0 }
        $run = & $restore 'live-r2-one-property' 'R2' 'Changed after the backup by the eval: the restore sends one PATCH with that property.' @{ objects = @($changed) }
        $diff = & $restoredDiff $key
        $bad = & $failedSteps $run
        & $addEval 'L1' 'Round trip, update' $(if (-not $bad -and -not $diff -and @($run.Results).Count) { 'Passed' } else { 'Failed' }) (@($bad) -join '; ') $diff
        $left = & $planWrites
        & $addEval 'L3' 'Idempotent after an update' $(if (-not $left) { 'Passed' } else { 'Failed' }) (@($left) -join '; ') @()

        # L4: remove the child and restore it.
        if ($child) {
            $removePath = $child.RemovePath.Replace('{id}', [uri]::EscapeDataString($key)).Replace('{ref}', [uri]::EscapeDataString($users[0]))
            $removed = Send-MtRestoreRequest -Method DELETE -Path $removePath -ApiVersion $api
            if ($removed.Status -ge 300) { throw "Could not remove the user from the test object: $($removed.Status) $($removed.Body)" }
            $isWithout = { param($json) $json -and -not ([string]$json).Contains([string]$users[0]) }
            $without = & $readUntil $key $isWithout
            if (-not $read.Settled) {
                # Without a visible removal the restore has nothing to add back, and L4 would pass without testing it.
                & $addEval 'L4' "Children ($($child.Property))" 'Skipped' "The removed $($child.Property -replace 's$') still showed after $VerifySeconds seconds." @()
            } else {
                $run = & $restore "live-r4-$($child.Property)-removed" 'R4' "A $($child.Property -replace 's$') removed after the backup is added back." @{ objects = @($without) }
                $back = & $readUntil $key $hasChild
                $backSettled = $read.Settled
                $bad = @(& $failedSteps $run)
                # The restore must have sent the add, and Graph must have accepted it.
                $accepted = @($captures[$captures.Count - 1].Writes | Where-Object { $_.Method -eq 'POST' -and [string]$_.Path -eq $addPath -and $_.Status -ge 200 -and $_.Status -lt 300 })
                if (-not $accepted.Count) { $bad += "Graph did not accept an add of the $($child.Property -replace 's$')" }
                if (-not $backSettled) { $bad += "the $($child.Property -replace 's$') did not read back three times in a row" }
                & $addEval 'L4' "Children ($($child.Property))" $(if (-not $bad -and @($run.Results).Count -and (& $hasChild $back)) { 'Passed' } else { 'Failed' }) (@($bad) -join '; ') @()
            }
        }

        # L4: clear the collection and restore it.
        if ($collection) {
            & $writeCollection '[]'
            $isCleared = { param($json) $json -and -not ([string]$json).Contains([string]$groups[0]) }
            $cleared = & $readUntil $key $isCleared
            if (-not $read.Settled) {
                & $addEval 'L4' "Collection ($($collection.Property))" 'Skipped' "The cleared $($collection.Property) still showed after $VerifySeconds seconds." @()
            } else {
                $run = & $restore "live-r4-$($collection.Property)-cleared" 'R4' "The $($collection.Property) list was cleared after the backup: the restore writes it back." @{ objects = @($cleared) }
                $back = & $readUntil $key $hasChild
                $bad = @(& $failedSteps $run)
                if (-not $read.Settled) { $bad += "the $($collection.Property) did not read back three times in a row" }
                & $addEval 'L4' "Collection ($($collection.Property))" $(if (-not $bad -and @($run.Results).Count -and (& $hasChild $back)) { 'Passed' } else { 'Failed' }) (@($bad) -join '; ') @()
            }
        }

        # L2: delete, then undelete (when the recipe can and the tenant kept it), then recreate.
        $gone = { param($json) -not $json }
        if ($recipe.Supports('undelete')) {
            # Never delete an object that no longer carries the test prefix (someone may have renamed it during the run).
            $current = Read-MtRestoreLiveObject -Entry $entry -Key $key
            $currentName = if ($current) { [string]($current | ConvertFrom-Json).($eval.NameProperty) } else { '' }
            if (-not $currentName.StartsWith([Maester.Engine.Backup.Restore.MtRestoreEval]::Prefix, [System.StringComparison]::Ordinal)) {
                throw "The test object $key is now named '$currentName', not $([Maester.Engine.Backup.Restore.MtRestoreEval]::Prefix)...; the eval does not delete it."
            }
            $null = Send-MtRestoreRequest -Method DELETE -Path $recipe.PathFor($key) -ApiVersion $api
            $null = & $readUntil $key $gone
            if ($eval.PurgePath) {
                # The recycle bin can take a minute or more to list a deleted object: wait for three reads in a row.
                $binPath = "$api/$($eval.PurgePath.Replace('{id}', [uri]::EscapeDataString($key)).TrimStart('/'))"
                $seen = 0
                $until = [datetime]::UtcNow.AddSeconds(120)
                while ($seen -lt 3 -and [datetime]::UtcNow -lt $until) {
                    try { $null = Invoke-MtGraphTransport -Method GET -Uri $binPath -OutputType Json; $seen++ } catch { $seen = 0 }
                    if ($seen -lt 3) { Start-Sleep -Seconds 2 }
                }
            }
            $rows = @(New-MtRestorePlan -Path $StorePath -Type $Type -Key $key @quiet 6>$null)
            $step = @($rows | Where-Object { $_.Key -eq $key -and $_.Action -ne 'noChange' })[0]
            if ($step -and $step.Action -eq 'undelete') {
                $run = & $restore 'live-r3-deleted-undelete' 'R3' 'Deleted after the backup: it is restored from the recycle bin with its id.' @{ objects = @(); deleted = @($backupJson) }
                $diff = & $restoredDiff $key
                $bad = & $failedSteps $run
                & $addEval 'L2' 'Round trip, undelete' $(if (-not $bad -and -not $diff) { 'Passed' } else { 'Failed' }) (@($bad) -join '; ') $diff
            } else {
                $why = if ($step) { "the plan chose $($step.Action): $($step.Reason)" } else { 'the plan had no step for the object' }
                & $addEval 'L2' 'Round trip, undelete' 'Skipped' $why @()
            }
        }
        if ($recipe.Supports('create')) {
            $problems = [System.Collections.Generic.List[string]]::new()
            foreach ($p in @(Remove-MtRestoreEvalObject -Recipe $recipe -Key $key -Confirm:$false)) { $problems.Add($p) }
            $null = & $readUntil $key $gone
            if (-not $problems.Count -and $eval.PurgePath) {
                $binPath = "$api/$($eval.PurgePath.Replace('{id}', [uri]::EscapeDataString($key)).TrimStart('/'))"
                try {
                    $null = Invoke-MtGraphTransport -Method GET -Uri $binPath -OutputType Json
                    $problems.Add('it is still there')
                } catch {
                    if (-not (Get-MtBackupGraphError -ErrorRecord $_).NotFound) { $problems.Add($_.Exception.Message) }
                }
            }
            if ($problems.Count) {
                # Still in the recycle bin, so a restore would undelete it: the recreate cannot be tested here.
                & $addEval 'L2' 'Round trip, recreate' 'Skipped' ("The test object could not be emptied from the recycle bin: " + ($problems -join '; ')) @()
            } else {
                $run = & $restore 'live-r3-deleted-recreate' 'R3' 'Deleted after the backup and gone from the recycle bin: it is recreated with a new id.' @{ objects = @() }
                $newKey = @($run.Results | Where-Object { $_.Action -eq 'create' -and $_.LiveKey } | ForEach-Object LiveKey)[0]
                # A cmdlet type's new object has its old name, so the key may already be listed.
                if ($newKey -and -not $created.Contains([string]$newKey)) { $created.Add([string]$newKey) }
                $diff = if ($newKey) { & $restoredDiff $newKey } else { @('(nothing was created)') }
                $bad = @(& $failedSteps $run)
                & $addEval 'L2' 'Round trip, recreate' $(if (-not $bad -and -not $diff) { 'Passed' } else { 'Failed' }) (@($bad) -join '; ') $diff
                $left = & $planWrites
                & $addEval 'L3' 'Idempotent after a recreate' $(if (-not $left) { 'Passed' } else { 'Failed' }) (@($left) -join '; ') @()
            }
        }
    } catch {
        $failure = $_.Exception.Message
    } finally {
        # L5: remove every test object, and check nothing else changed.
        $cleanup = [System.Collections.Generic.List[string]]::new()
        try {
            $reported = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($k in @($created | Where-Object { $_ })) {
                try {
                    foreach ($p in @(Remove-MtRestoreEvalObject -Recipe $recipe -Key $k -Confirm:$false)) { $cleanup.Add($p); $null = $reported.Add($k) }
                } catch {
                    $cleanup.Add("Could not remove test object $k`: $($_.Exception.Message)"); $null = $reported.Add($k)
                }
            }
            Start-Sleep -Seconds $(if ($created.Count) { 5 } else { 0 })
            $after = Get-MtRestoreEvalInventory -Entry $entry -Recipe $recipe
            # A test object the run lost track of, such as one a failed restore created: remove it too.
            $untracked = @($after.Eval | Where-Object { -not $created.Contains([string]$_.Id) -and ([string]$_.DisplayName).StartsWith($name, [System.StringComparison]::Ordinal) })
            if ($untracked.Count) {
                foreach ($leftover in $untracked) {
                    try {
                        foreach ($p in @(Remove-MtRestoreEvalObject -Recipe $recipe -Key ([string]$leftover.Id) -Confirm:$false)) { $cleanup.Add($p) }
                    } catch {
                        $cleanup.Add("Could not remove test object $($leftover.Id)`: $($_.Exception.Message)")
                    }
                }
                Start-Sleep -Seconds 5
                $after = Get-MtRestoreEvalInventory -Entry $entry -Recipe $recipe
            }
            foreach ($leftover in @($after.Eval | Where-Object { ([string]$_.DisplayName).StartsWith($name, [System.StringComparison]::Ordinal) })) { $cleanup.Add("Test object still in the tenant: $($leftover.Id) $($leftover.DisplayName)") }
            if ($eval.PurgePath) {
                foreach ($k in @($created | Where-Object { -not $reported.Contains($_) })) {
                    $binPath = "$api/$($eval.PurgePath.Replace('{id}', [uri]::EscapeDataString($k)).TrimStart('/'))"
                    try {
                        $null = Invoke-MtGraphTransport -Method GET -Uri $binPath -OutputType Json
                        $cleanup.Add("Test object still in the recycle bin: $k")
                    } catch {
                        if (-not (Get-MtBackupGraphError -ErrorRecord $_).NotFound) { $cleanup.Add("Could not check the recycle bin for $k`: $($_.Exception.Message)") }
                    }
                }
            }
            foreach ($p in @($parents | Where-Object { $_ })) {
                try {
                    foreach ($problem in @(Remove-MtRestoreEvalObject -Recipe $parentRecipe -Key $p -Confirm:$false)) { $cleanup.Add("Test parent: $problem") }
                } catch {
                    $cleanup.Add("Could not remove the test parent $p`: $($_.Exception.Message)")
                }
            }
            foreach ($g in @($groups | Where-Object { $_ })) {
                $removedGroup = Send-MtRestoreRequest -Method DELETE -Path "/groups/$([uri]::EscapeDataString($g))" -ApiVersion 'v1.0'
                if ($removedGroup.Status -ge 300 -and $removedGroup.Status -ne 404) { $cleanup.Add("Could not remove the test group $g`: $($removedGroup.Status)") }
                # Emptied from the recycle bin too; Graph can take a moment to list it there.
                $until = [datetime]::UtcNow.AddSeconds(60)
                do {
                    $purged = Send-MtRestoreRequest -Method DELETE -Path "/directory/deletedItems/$([uri]::EscapeDataString($g))" -ApiVersion 'v1.0'
                    if ($purged.Status -lt 300) { break }
                    Start-Sleep -Seconds 3
                } while ([datetime]::UtcNow -lt $until)
                if ($purged.Status -ge 300) { $cleanup.Add("The test group $g was deleted but not emptied from the recycle bin ($($purged.Status)); it is emptied by itself after 30 days.") }
            }
            $others = [System.Collections.Generic.List[string]]::new()
            if ($null -ne $before) {
                foreach ($id in $before.Keys) {
                    if (-not $after.Others.ContainsKey($id)) { $others.Add("$id is gone") } elseif ($after.Others[$id] -ne $before[$id]) { $others.Add("$id changed") }
                }
                foreach ($id in $after.Others.Keys) { if (-not $before.ContainsKey($id)) { $others.Add("$id is new") } }
            }
            if ($others.Count) { $cleanup.Add("Other objects of the type: $($others -join ', ') (a change another admin made during the run also shows here)") }
        } catch {
            $cleanup.Add("Clean up failed: $($_.Exception.Message)")
        }
        $detail = @($cleanup | Select-Object -Unique) -join '; '
        & $addEval 'L5' 'Clean up' $(if ($cleanup.Count -or $null -eq $before) { 'Failed' } else { 'Passed' }) $detail @()
    }

    $status = if ($failure -or @($evals | Where-Object Result -EQ 'Failed').Count) { 'Failed' } else { 'Passed' }
    [pscustomobject]@{
        PSTypeName = 'Maester.RestoreEvalResult'
        Type       = $Type
        Status     = $status
        Error      = $failure
        Evals      = @($evals)
        Seconds    = [math]::Round(([datetime]::UtcNow - $started).TotalSeconds)
        Captures   = @($captures)
    }
}
