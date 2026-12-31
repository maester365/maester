function Invoke-MtRestore {
    <#
    .SYNOPSIS
    Runs a restore plan made by New-MtRestorePlan: writes each step to the tenant and reads it back.

    .DESCRIPTION
    Invoke-MtRestore runs the steps of a saved restore plan in order. For each step it checks that the object has not
    changed since the plan was made, sends the step's requests, and reads the object back until it matches the backup
    (up to a minute, as Microsoft Graph can take a moment to show a write). Every step is recorded in the plan's
    journal in the backup store (restores/<planId>/journal.ndjson), and each object a restore recreates is recorded
    with its new id, so a later plan does not create it again.

    The run stops at the first step that fails. Fix the cause and run Invoke-MtRestore -PlanId again: the steps that
    are done are not sent again, so the run continues where it stopped, on this machine or any other that opens the
    same store. When a step fails, run Export-MtRestoreDiagnostic -PlanId to collect what is needed to fix it.

    The run holds the store's lock for the tenant, so a backup or another restore of the same tenant waits for it.

    Sign in with Connect-Maester -Restore, as an admin where you can: Graph brings back a deleted Conditional Access
    policy or named location with its id only for a signed-in admin.

    .EXAMPLE
    Invoke-MtRestore -PlanId 20261227T043000Z-1a2b3c4d

    Runs the plan after asking to confirm.

    .EXAMPLE
    New-MtRestorePlan -Type 'entra/named-location-policy' -Key 'fa4efa4e-0000-4000-8000-00000000b001' | Invoke-MtRestore -Confirm:$false

    Plans and runs the restore of one named location without asking.

    .EXAMPLE
    Invoke-MtRestore -PlanId 20261227T043000Z-1a2b3c4d -StepId s1, s2

    Runs only steps s1 and s2 of the plan.

    .LINK
    https://maester.dev/docs/commands/Invoke-MtRestore
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        # The folder of the backup store. Defaults to ./maester-backup.
        [Parameter()]
        [string] $Path = './maester-backup',

        # The plan to run, as New-MtRestorePlan returned it.
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string] $PlanId,

        # Only these steps of the plan.
        [Parameter()]
        [string[]] $StepId,

        # How long to read an object back before reporting that it differs from the backup. Defaults to 60.
        [Parameter()]
        [ValidateRange(0, 600)]
        [int] $VerifySeconds = 60
    )

    begin {
        $planIds = [System.Collections.Generic.List[string]]::new()
    }

    process {
        if (-not $planIds.Contains($PlanId)) { $planIds.Add($PlanId) }
    }

    end {
        $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not (Test-Path -LiteralPath $root -PathType Container)) {
            throw "There is no backup store in '$root'."
        }
        $context = Get-MgContext
        if (-not $context) { throw 'Connect to the tenant first: Connect-Maester -Restore.' }
        $store = Get-MtBackupStore -Path $root
        $recipes = Get-MtRestoreRecipe

        foreach ($id in $planIds) {
            $plan = [Maester.Engine.Backup.Restore.MtRestoreJournal]::LoadPlan($store, $id)
            if ($plan.TenantId -ne [string]$context.TenantId) {
                throw "Plan $id is for tenant $($plan.TenantId), but you are connected to $($context.TenantId)."
            }
            $writes = @($plan.Steps | Where-Object { $_.Action -in 'update', 'create', 'undelete', 'children', 'remove' } |
                    Where-Object { -not $StepId -or $StepId -contains $_.Id })
            if ($writes.Count -eq 0) {
                Write-Information "Plan $id has nothing to write." -InformationAction Continue
                ConvertTo-MtRestorePlanRow -Plan $plan
                continue
            }
            $summary = ($writes | ForEach-Object { "$($_.Id) $($_.Action) $($_.Type) $(if ($_.Name) { $_.Name } else { $_.Key })" }) -join "`n"
            if (-not $PSCmdlet.ShouldProcess("tenant $($plan.TenantId)", "Restore $($writes.Count) step(s) of plan $id`n$summary")) { continue }

            $live = Get-MtRestoreLiveSource -Recipes $recipes
            $apiVersions = @{}
            foreach ($r in $recipes.Values) { $apiVersions[$r.Type] = $r.ApiVersion }
            $currentType = @{ Value = $null }
            $sendRequest = ${function:Send-MtRestoreRequest}
            $send = [System.Func[string, string, string, Maester.Engine.Backup.Restore.MtRestoreResponse]] {
                param([string] $method, [string] $requestPath, [string] $body)
                & $sendRequest -Method $method -Path $requestPath -Body $body -ApiVersion $apiVersions[$currentType.Value]
            }.GetNewClosure()

            $runner = [Maester.Engine.Backup.Restore.MtRestoreRunner]::new($store, $plan, $recipes, $send, $live.GetLive)
            $runner.VerifySeconds = $VerifySeconds
            if ($plan.RemoveAdded) {
                # Removals check again, on the tenant as it is now, that they keep the runner's own access and the last
                # of what a recipe says the tenant must keep.
                $runner.ListLive = $live.ListLive
                $runner.CallerId = Get-MtRestoreCallerId -Context $context
            }
            if ($StepId) { $runner.StepIds = [string[]]$StepId }
            $stepsById = @{}
            foreach ($s in $plan.Steps) { $stepsById[$s.Id] = $s }
            $runner.OnEvent = [System.Action[Maester.Engine.Backup.Restore.MtRestoreJournalEntry]] {
                param($entry)
                if ($entry.StepId -and $stepsById.ContainsKey($entry.StepId)) { $currentType.Value = $stepsById[$entry.StepId].Type }
                if ($entry.StepId) {
                    $line = "Restore $($entry.StepId): $($entry.Status)" + $(if ($entry.Message) { " - $($entry.Message)" } else { '' })
                    Write-Verbose $line
                }
            }.GetNewClosure()

            $result = $runner.Run()
            if ($result.Status -eq 'succeeded') {
                Write-Information $result.Message -InformationAction Continue
            } else {
                Write-Warning $result.Message
            }
            foreach ($step in $result.Steps) {
                [pscustomobject]@{
                    PSTypeName = 'Maester.RestoreStepResult'
                    PlanId     = $id
                    StepId     = $step.StepId
                    Action     = $step.Action
                    Type       = $step.Type
                    Name       = $step.Name
                    Status     = $step.Status
                    LiveKey    = $step.LiveKey
                    Message    = $step.Message
                    Warnings   = $step.Warnings
                }
            }
        }
    }
}
