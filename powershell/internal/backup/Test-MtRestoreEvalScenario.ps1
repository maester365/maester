function Test-MtRestoreEvalScenario {
    <#
    .SYNOPSIS
    Internal: Replays a restore scenario against the emulated tenant and returns where the result differs from what it
    expects.

    .DESCRIPTION
    Writes the scenario's backup.json to a throwaway store, seeds the emulated tenant from live.json
    (Enable-MtGraphFixture -Mode Emulate), plans and runs the restore, and compares the plan, the steps' statuses and
    the writes with expected-plan.json and expected-requests.json, the way RestoreScenarios.Tests.ps1 does. Invoke-
    MtRestoreEval runs it on each scenario it generates, so a contributor knows before opening a pull request that the
    emulator agrees with what Graph did. Returns the differences; none means the scenario passes offline.

    .EXAMPLE
    Test-MtRestoreEvalScenario -Folder ./eval/scenarios/entra/group/live-r2-one-property

    Returns nothing when the scenario replays as expected.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        # The scenario folder.
        [Parameter(Mandatory)]
        [string] $Folder
    )

    $read = { param([string] $name) $file = Join-Path -Path $Folder -ChildPath $name; if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -Depth 50 } }
    # JSON text with object keys sorted, so two bodies compare equal whatever order their properties are in.
    $sort = {
        param($node)
        if ($node -is [System.Collections.IDictionary]) {
            $o = [ordered]@{}
            foreach ($k in ($node.Keys | Sort-Object -CaseSensitive)) { $o[$k] = & $sort $node[$k] }
            return $o
        }
        if ($node -is [System.Collections.IList]) { return , @($node | ForEach-Object { & $sort $_ }) }
        return $node
    }
    $sorted = {
        param($value)
        if ($null -eq $value -or ($value -is [string] -and [string]::IsNullOrWhiteSpace($value))) { return '' }
        $text = if ($value -is [string]) { $value } else { ConvertTo-Json -InputObject $value -Depth 50 -Compress }
        ConvertTo-Json -InputObject (& $sort ($text | ConvertFrom-Json -AsHashtable -Depth 50 -NoEnumerate)) -Depth 50 -Compress
    }
    $scenario = & $read 'scenario.json'
    $backup = @(& $read 'backup.json')
    $expectedPlan = @(& $read 'expected-plan.json')
    $expectedRequests = @(& $read 'expected-requests.json' | Where-Object { $_ })
    $store = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('maester-eval-' + [guid]::NewGuid().ToString('n'))
    $problems = [System.Collections.Generic.List[string]]::new()
    # The replay turns on a fixture of its own; a fixture the caller had on (an emulated tenant in Maester's tests) is
    # put back afterwards, with its in-memory state and its command stand-ins.
    $previous = $__MtSession.GraphFixture
    $standIns = @{ 'Get-MgContext' = ${function:script:Get-MgContext}; 'Invoke-MgGraphRequest' = ${function:script:Invoke-MgGraphRequest} }
    try {
        $null = Write-MtRestoreEvalSnapshot -Path $store -TenantId $scenario.context.tenantId -At ([datetime]'2026-12-01T01:00:00Z') -Confirm:$false -Object @(
            $backup | ForEach-Object { @{ type = $_.type; key = $_.key; json = ($_.object | ConvertTo-Json -Depth 50 -Compress) } })
        $null = Enable-MtGraphFixture -Mode Emulate -Path (Split-Path -Path $Folder -Parent) -Scenario (Split-Path -Path $Folder -Leaf)
        $quiet = @{ Confirm = $false; InformationAction = 'SilentlyContinue'; WarningAction = 'SilentlyContinue' }
        $rows = @($scenario.targets | ForEach-Object { New-MtRestorePlan -Path $store -Type $_.type -Key $_.key @quiet 6>$null })
        $results = @()
        if ($scenario.apply -and @($rows | Where-Object { $_.Action -in 'update', 'create', 'undelete', 'children', 'remove' }).Count) {
            $results = @(Invoke-MtRestore -Path $store -PlanId $rows[0].PlanId -VerifySeconds 1 @quiet 6>$null)
        }
        $writes = @((Get-MtGraphFixtureStatus).Requests | Where-Object IsWrite)
        $status = @{}
        foreach ($r in $results) { $status[$r.StepId] = $r.Status }
        $actualPlan = @($rows | ForEach-Object {
                $state = if ($status.ContainsKey($_.StepId)) { $status[$_.StepId] } elseif ($_.Action -eq 'noChange') { 'noChange' } else { 'skipped' }
                '{0} {1} {2} {3}' -f $_.Type, $_.Key, $_.Action, $state })
        $wantPlan = @($expectedPlan | ForEach-Object { '{0} {1} {2} {3}' -f $_.type, $_.key, $_.action, $_.status })
        if (($actualPlan -join "`n") -ne ($wantPlan -join "`n")) { $problems.Add("plan: expected [$($wantPlan -join '; ')], got [$($actualPlan -join '; ')]") }
        $actualWrites = @($writes | ForEach-Object { '{0} {1} {2} {3}' -f $_.Method, $_.Path, $_.Status, (& $sorted $_.Body) })
        $wantWrites = @($expectedRequests | ForEach-Object { '{0} {1} {2} {3}' -f $_.method, $_.path, $_.status, (& $sorted $_.body) })
        for ($i = 0; $i -lt [math]::Max($actualWrites.Count, $wantWrites.Count); $i++) {
            $a = if ($i -lt $actualWrites.Count) { $actualWrites[$i] } else { '(none)' }
            $w = if ($i -lt $wantWrites.Count) { $wantWrites[$i] } else { '(none)' }
            if ($a -ne $w) { $problems.Add("write $($i + 1): Graph accepted $w; the emulator saw $a") }
        }
        foreach ($m in @((Get-MtGraphFixtureStatus).Missing)) { $problems.Add("the emulator has no answer for $($m.Key)") }
    } catch {
        $problems.Add("replay failed: $($_.Exception.Message)")
    } finally {
        if ($__MtSession.GraphFixture -and -not [object]::ReferenceEquals($__MtSession.GraphFixture, $previous)) { $null = Disable-MtGraphFixture }
        if ($previous) {
            $__MtSession.GraphFixture = $previous
            foreach ($name in @($standIns.Keys)) { if ($standIns[$name]) { Set-Item -Path "function:script:$name" -Value $standIns[$name] } }
            Clear-MtGraphCache
        }
        Remove-Item -LiteralPath $store -Recurse -Force -ErrorAction SilentlyContinue
    }
    return [string[]]$problems.ToArray()
}
