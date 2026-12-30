function Write-MtRestoreDerivedScenario {
    <#
    .SYNOPSIS
    Internal: Writes the offline restore scenarios a live eval cannot run against a real tenant, from the ones it wrote:
    a write Graph refuses (R7) and a reference to an object that is gone (R5).

    .DESCRIPTION
    A live eval (Invoke-MtRestoreEval -GenerateMockData) writes the scenarios it ran: R1 no change, R2 one property, R3
    deleted, R4 children or a collection. Two more evals every recipe needs cannot be run safely in a tenant, so they are
    derived from those, with the same fake ids:

    - R7 bad request, from live-r2-one-property: the emulated tenant answers the restore's first write with 400, so the
      step fails and nothing after it is sent.
    - R5 missing reference, from the R4 scenario of a collection (an Intune policy's assignments to the eval's test
      group), when the recipe has dependsOn: the test group is no longer in the tenant and not in the backup, so the
      object is blocked and nothing is sent.

    Returns each folder written.

    .EXAMPLE
    Write-MtRestoreDerivedScenario -Folder ./maester-restore-eval/<run>/scenarios/intune/device-configuration -Recipe $recipe

    Writes r7-bad-request and r5-missing-reference beside the live scenarios.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param(
        # The type's scenario folder, which holds the live-* scenarios the eval wrote.
        [Parameter(Mandatory)]
        [string] $Folder,

        # The type's restore recipe (MtRestoreRecipe).
        [Parameter(Mandatory)]
        [object] $Recipe
    )

    $read = { param([string] $Path, [string] $Name) Get-Content -LiteralPath (Join-Path -Path $Path -ChildPath $Name) -Raw | ConvertFrom-Json -Depth 50 }
    $write = {
        param([string] $Name, [hashtable] $Files)
        $target = Join-Path -Path $Folder -ChildPath $Name
        if (-not $PSCmdlet.ShouldProcess($target, 'Write restore scenario')) { return }
        $null = New-Item -Path $target -ItemType Directory -Force
        foreach ($file in $Files.Keys) {
            $text = ConvertTo-Json -InputObject $Files[$file] -Depth 50
            [System.IO.File]::WriteAllText((Join-Path -Path $target -ChildPath $file), $text + "`n", [System.Text.UTF8Encoding]::new($false))
        }
        $target
    }

    # R7: the first write of the R2 restore is refused.
    $r2 = Join-Path -Path $Folder -ChildPath 'live-r2-one-property'
    if (Test-Path -LiteralPath (Join-Path -Path $r2 -ChildPath 'expected-requests.json')) {
        $requests = @(& $read $r2 'expected-requests.json' | Where-Object { $_ })
        if ($requests.Count) {
            $first = $requests[0]
            $scenario = & $read $r2 'scenario.json'
            $scenario.name = 'r7-bad-request'
            $scenario.eval = 'R7'
            $scenario.description = "Graph refuses the restore's $($first.method) with 400: the step fails, nothing after it is sent, and the run stops with Graph's message."
            $scenario.source = 'Derived from live-r2-one-property by Invoke-MtRestoreEval: the emulated tenant answers the first write with 400.'
            $live = & $read $r2 'live.json'
            $fault = [ordered]@{
                method = [string]$first.method; path = '^' + [regex]::Escape([string]$first.path) + '$'; status = 400; times = 1
                body   = [ordered]@{ error = [ordered]@{ code = 'BadRequest'; message = 'The emulated tenant refuses this write.' } }
            }
            $live | Add-Member -NotePropertyName faults -NotePropertyValue @($fault) -Force
            $failed = $false
            $plan = @(& $read $r2 'expected-plan.json' | ForEach-Object {
                    $state = $_.status
                    if ($state -notin 'noChange', 'skipped') { $state = if ($failed) { 'skipped' } else { 'failed' }; $failed = $true }
                    [ordered]@{ type = $_.type; key = $_.key; action = $_.action; status = $state }
                })
            $refused = [ordered]@{ method = $first.method; path = $first.path; status = 400; body = $first.body }
            & $write 'r7-bad-request' @{
                'scenario.json' = $scenario; 'backup.json' = @(& $read $r2 'backup.json'); 'live.json' = $live
                'expected-plan.json' = $plan; 'expected-requests.json' = @($refused)
            }
        }
    }

    # R5: the object names the eval's test group, which is gone and not in the backup.
    if (@($Recipe.DependsOn).Count) {
        foreach ($collection in @($Recipe.Collections)) {
            $r4 = Join-Path -Path $Folder -ChildPath "live-r4-$($collection.Property)-cleared"
            if (-not (Test-Path -LiteralPath (Join-Path -Path $r4 -ChildPath 'scenario.json'))) { continue }
            $live = & $read $r4 'live.json'
            $groups = @($live.objects | Where-Object { $_.type -eq 'entra/group' })
            if (-not $groups.Count) { continue }
            $live.objects = @($live.objects | Where-Object { $_.type -ne 'entra/group' })
            $scenario = & $read $r4 'scenario.json'
            $scenario.name = 'r5-missing-reference'
            $scenario.eval = 'R5'
            $scenario.description = "The group the $($collection.Property) name is gone and not in the backup: the object is blocked, naming the group, and nothing is sent."
            $scenario.source = "Derived from live-r4-$($collection.Property)-cleared by Invoke-MtRestoreEval: the test group is removed from the tenant."
            $backup = @(& $read $r4 'backup.json')
            & $write 'r5-missing-reference' @{
                'scenario.json' = $scenario; 'backup.json' = $backup; 'live.json' = $live
                'expected-plan.json' = @([ordered]@{ type = $backup[0].type; key = $backup[0].key; action = 'blocked'; status = 'skipped' })
                'expected-requests.json' = @()
            }
            break
        }
    }
}
