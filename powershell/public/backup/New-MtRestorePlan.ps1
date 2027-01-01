function New-MtRestorePlan {
    <#
    .SYNOPSIS
    Plans the restore of configuration objects from a Maester Backup snapshot, without changing the tenant.

    .DESCRIPTION
    New-MtRestorePlan compares the objects you name, as they are in a backup snapshot, with the tenant, and works out
    what a restore would do for each: nothing (it already matches), update the properties that differ, bring a
    deleted object back from the recycle bin with its id, or recreate it with a new id. It also follows what each object
    depends on, such as the named locations and groups a Conditional Access policy names, and puts those first.

    Nothing is written to the tenant. The plan is saved in the backup store (restores/<planId>/plan.json) and its steps
    are returned, so you can review them and then run the plan with Invoke-MtRestore -PlanId, on this machine or on
    any other that opens the same store.

    A dependency that was deleted is restored only when you add -IncludeDependencies; otherwise its step, and the steps
    that need it, are blocked. To point references at an object that already exists instead, use -Map.

    Members, owners and other related objects the tenant has but the backup does not are kept, and the plan says how
    many. Add -RemoveAdded to remove them as well, for example to undo someone adding themselves to a privileged group.
    An object always keeps one owner.

    Leave out -Key to restore every object of a type that the snapshot holds. With -RemoveAdded, objects of that type
    that are in the tenant but not in the snapshot are removed too, when the type's recipe says how. For directory role
    assignments (entra/role-assignment-schedule) this removes the role assignments made after the backup, such as
    someone giving themselves Global Administrator. Review those steps before you run the plan.

    Add -Property to put back only some properties of an object, such as one exclusion of a Conditional Access policy,
    and leave its other differences as the tenant has them. A property is a dotted path, such as
    conditions.users.excludeUsers; a list is put back whole, and a block (conditions) with everything in it. Show-MtBackup
    makes these plans when you choose properties in its Compare or History screen.

    Only types with a restore recipe can be restored: entra/conditional-access-policy, entra/named-location-policy,
    entra/authorization-policy and entra/group to start with. A type without one shows a blocked step that says so.

    Sign in with Connect-Maester -Restore. Planning only reads the tenant.

    .EXAMPLE
    New-MtRestorePlan -Type 'entra/conditional-access-policy' -Key 'fa4efa4e-0000-4000-8000-00000000c001'

    Plans the restore of one Conditional Access policy from the latest snapshot of the connected tenant.

    .EXAMPLE
    Get-MtBackupObject -Type 'entra/conditional-access-policy' -Name 'Block legacy*' | New-MtRestorePlan -IncludeDependencies

    Plans the restore of the matching policies and recreates any named location or group they need that was deleted.

    .EXAMPLE
    New-MtRestorePlan -Type 'entra/conditional-access-policy' -Key 'fa4efa4e-0000-4000-8000-00000000c001' -Map @{ 'fa4efa4e-0000-4000-8000-00000000b001' = 'fa4efa4e-0000-4000-8000-00000000b002' } | Invoke-MtRestore

    Restores a policy, pointing it at another named location than the deleted one it named, and runs the plan.

    .EXAMPLE
    New-MtRestorePlan -Type 'entra/conditional-access-policy' -Key 'fa4efa4e-0000-4000-8000-00000000c001' -Property 'conditions.users.excludeUsers', 'state'

    Plans putting back only the policy's excluded users and its state; any other change to the policy is kept.

    .EXAMPLE
    New-MtRestorePlan -Type 'entra/group' -Key 'fa4efa4e-0000-4000-8000-00000000a001' -RemoveAdded

    Plans putting a group's members and owners back to the backup: missing ones are added and ones added since are removed.

    .EXAMPLE
    New-MtRestorePlan -Type 'entra/role-assignment-schedule' -RemoveAdded

    Plans putting back every permanent directory role assignment in the latest snapshot, and removing the ones made
    since. Assignments that come from a group or a PIM activation, and time-bound ones, are left alone.

    .LINK
    https://maester.dev/docs/commands/New-MtRestorePlan
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        # The folder of the backup store. Defaults to ./maester-backup.
        [Parameter()]
        [string] $Path = './maester-backup',

        # The catalogue type of the objects to restore, such as entra/conditional-access-policy.
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string] $Type,

        # The keys (ids) of the objects in the backup. Leave out for a type with one object per tenant (entra/authorization-policy),
        # or to restore every object of the type in the snapshot.
        [Parameter(ValueFromPipelineByPropertyName)]
        [AllowEmptyString()]
        [AllowEmptyCollection()]
        [string[]] $Key = @(''),

        # Put back only these properties of each object (dotted paths, such as conditions.users.excludeUsers, or a related
        # list such as members); the object's other differences are left as they are. Leave out to restore whole objects.
        [Parameter(ValueFromPipelineByPropertyName)]
        [AllowEmptyCollection()]
        [string[]] $Property,

        # The snapshot to restore from. Defaults to the latest snapshot of the connected tenant.
        [Parameter(ValueFromPipelineByPropertyName)]
        [string] $SnapshotId,

        # Recreate deleted objects that the objects being restored depend on (they get new ids).
        [Parameter()]
        [switch] $IncludeDependencies,

        # Remove group members, owners and other related objects that the tenant has and the backup does not. Without
        # it they are kept and the plan reports them. Use it to undo access someone added after the backup. With no -Key,
        # it also removes objects of the type that the snapshot does not hold, when the type's recipe says how.
        [Parameter()]
        [switch] $RemoveAdded,

        # Point references to a key in the backup at an object that exists in the tenant: @{ '<key in the backup>' = '<id in the tenant>' }.
        [Parameter()]
        [hashtable] $Map
    )

    begin {
        $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not (Test-Path -LiteralPath $root -PathType Container)) {
            throw "There is no backup store in '$root'. Run Backup-MtTenant -Path '$Path' to create one."
        }
        $context = Get-MgContext
        if (-not $context) { throw 'Connect to the tenant first: Connect-Maester -Restore.' }
        $store = Get-MtBackupStore -Path $root
        $targets = [System.Collections.Generic.List[object]]::new()
        $snapshot = $null
    }

    process {
        $id = $SnapshotId
        if (-not $id) {
            $id = @(Get-MtBackupSnapshot -Store $store -TenantId ([string]$context.TenantId)) | Select-Object -Last 1
            if (-not $id) { throw "The backup store in '$root' has no snapshot of tenant $($context.TenantId)." }
        }
        if ($snapshot -and $snapshot -ne $id) { throw 'All the objects of one plan must come from the same snapshot.' }
        $snapshot = $id
        foreach ($k in @($Key)) { $targets.Add([Maester.Engine.Backup.Restore.MtRestoreTarget]::new($Type, [string]$k, [string[]]@($Property | Where-Object { $_ }))) }
    }

    end {
        if ($targets.Count -eq 0) { return }
        if (-not ([string]$snapshot).EndsWith("_$($context.TenantId)", [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Snapshot $snapshot is not of the connected tenant $($context.TenantId). Restoring into another tenant is not supported yet."
        }
        $recipes = Get-MtRestoreRecipe
        $live = Get-MtRestoreLiveSource -Recipes $recipes
        $planner = [Maester.Engine.Backup.Restore.MtRestorePlanner]::new($store, $snapshot, $recipes, $live.LiveSource)
        $planner.IncludeDependencies = $IncludeDependencies.IsPresent
        $planner.RemoveAdded = $RemoveAdded.IsPresent
        if ($RemoveAdded) { $planner.CallerId = Get-MtRestoreCallerId -Context $context }
        $planner.AppOnly = (Test-MtGraphAppOnlyContext -Context $context)
        $planner.MaesterVersion = [string]$ExecutionContext.SessionState.Module.Version
        if ($Map) { foreach ($k in $Map.Keys) { $planner.Map[[string]$k] = [string]$Map[$k] } }
        foreach ($pair in [Maester.Engine.Backup.Restore.MtRestoreJournal]::ReadLineage($store, [string]$context.TenantId).GetEnumerator()) {
            $planner.Lineage[$pair.Key] = $pair.Value
        }

        $plan = $planner.Plan([Maester.Engine.Backup.Restore.MtRestoreTarget[]]$targets.ToArray())
        # Saving the plan writes to the store only; the tenant is never changed here.
        if ($PSCmdlet.ShouldProcess($root, "Save restore plan $($plan.PlanId)")) {
            $null = [Maester.Engine.Backup.Restore.MtRestoreJournal]::SavePlan($store, $plan)
            Write-Verbose "Saved restore plan $($plan.PlanId) in '$root'."
        }

        $writes = @($plan.Steps | Where-Object { $_.Action -in 'update', 'create', 'undelete', 'children', 'remove' }).Count
        $blocked = @($plan.Steps | Where-Object Action -EQ 'blocked').Count
        $message = "Restore plan $($plan.PlanId): $writes step(s) write to the tenant, $blocked blocked."
        if ($writes) { $message += " Review the steps, then run: Invoke-MtRestore -PlanId $($plan.PlanId)" }
        if (@($plan.Steps | Where-Object { $_.Action -eq 'blocked' -and $_.Reason -match '^There is no restore recipe' }).Count) {
            $message += ' Some types have no restore recipe yet. Install the Maester skills (Install-MtAgentSkill) and ask your AI agent to restore them with a script it writes for you (maester-restore-with-ai), or to write and test a recipe (maester-restore-recipe); see https://maester.dev/docs/backup/restore-coverage#restore-with-an-ai-agent.'
        }
        Write-Information $message -InformationAction Continue
        # Name the people behind each recipe the plan uses: who wrote it and who last tested it live.
        foreach ($type in @($plan.Steps | Where-Object { $_.Action -ne 'blocked' } | ForEach-Object Type | Sort-Object -Unique)) {
            if (-not $recipes.ContainsKey([string]$type)) { continue }
            $credit = Format-MtRestoreRecipeCredit -Recipe $recipes[[string]$type]
            if ($credit) { Write-Information $credit -InformationAction Continue }
        }

        ConvertTo-MtRestorePlanRow -Plan $plan
    }
}
