function Get-MtBackupBrowserRestoreHost {
    <#
    .SYNOPSIS
    Internal: Makes the host Show-MtBackup restores through, so the console browser plans and writes the way
    New-MtRestorePlan and Invoke-MtRestore do.

    .DESCRIPTION
    The host holds the connected tenant and account, the types that have a restore recipe, the catalogue's restore hints
    (for AI prompts) and two functions: one makes a plan with New-MtRestorePlan, the other runs it with Invoke-MtRestore.
    The browser has already asked the person to confirm, so the run does not ask again. Both run on the browser's thread,
    while Show-MtBackup waits for it; their output is kept off the screen.

    .EXAMPLE
    $restoreHost = Get-MtBackupBrowserRestoreHost -Root $root

    Returns the host for the store in $root.
    #>
    [CmdletBinding()]
    [OutputType([Maester.Engine.Backup.Browser.MtBrowserRestoreHost])]
    param(
        # The folder of the backup store.
        [Parameter(Mandatory)]
        [string] $Root
    )

    $restoreHost = [Maester.Engine.Backup.Browser.MtBrowserRestoreHost]::new()
    $restoreHost.StorePath = $Root
    $context = Get-MgContext
    if ($context -and $context.TenantId) {
        $restoreHost.ConnectedTenantId = [string]$context.TenantId
        $restoreHost.Account = if ($context.Account) { [string]$context.Account } elseif ($context.AppName) { "$($context.AppName) (app)" } else { [string]$context.ClientId }
    }
    try {
        foreach ($type in @((Get-MtRestoreRecipe).Keys)) { $null = $restoreHost.RecipeTypes.Add([string]$type) }
    } catch {
        Write-Verbose "Could not read the restore recipes: $_"
    }
    try {
        foreach ($entry in @(Get-MtBackupCatalogue)) {
            if ($entry.restore) { $restoreHost.RestoreHints[[string]$entry.type] = ($entry.restore | ConvertTo-Json -Depth 10 -Compress) }
        }
    } catch {
        Write-Verbose "Could not read the backup catalogue: $_"
    }

    # The scriptblocks run later, while Show-MtBackup waits in the browser: they carry $Root and the commands with them.
    $newPlan = ${function:New-MtRestorePlan}
    $invokeRestore = ${function:Invoke-MtRestore}
    $restoreHost.Plan = [System.Func[Maester.Engine.Backup.Browser.MtBrowserRestoreRequest, Maester.Engine.Backup.Restore.MtRestorePlan]] {
        param([Maester.Engine.Backup.Browser.MtBrowserRestoreRequest] $request)
        $targets = foreach ($t in $request.Targets) {
            [pscustomobject]@{ Type = $t.Type; Key = [string[]]@($t.Key); Property = [string[]]@($t.Properties); SnapshotId = $request.SnapshotId }
        }
        $parameters = @{
            Path = $Root; Confirm = $false; InformationAction = 'Ignore'; WarningAction = 'SilentlyContinue'; ErrorAction = 'Stop'
            IncludeDependencies = $request.IncludeDependencies; RemoveAdded = $request.RemoveAdded
        }
        $rows = @($targets | & $newPlan @parameters 6>$null)
        $planId = @($rows | Select-Object -ExpandProperty PlanId -Unique)[0]
        if (-not $planId) { throw 'New-MtRestorePlan made no plan.' }
        $store = [Maester.Engine.Backup.MtBackupStore]::Open($Root)
        return [Maester.Engine.Backup.Restore.MtRestoreJournal]::LoadPlan($store, $planId)
    }.GetNewClosure()
    $restoreHost.Run = [System.Func[string, Maester.Engine.Backup.Restore.MtRestoreStepResult[]]] {
        param([string] $planId)
        # The browser asked the person to confirm these steps (Enter, then y), so Invoke-MtRestore does not ask again.
        $results = @(& $invokeRestore -Path $Root -PlanId $planId -Confirm:$false -InformationAction Ignore -WarningAction SilentlyContinue -ErrorAction Stop 6>$null)
        $list = foreach ($r in $results) {
            $step = [Maester.Engine.Backup.Restore.MtRestoreStepResult]::new()
            $step.StepId = $r.StepId; $step.Action = $r.Action; $step.Type = $r.Type; $step.Name = $r.Name
            $step.Status = $r.Status; $step.LiveKey = $r.LiveKey; $step.Message = $r.Message
            $step.Warnings = [string[]]@($r.Warnings | Where-Object { $_ })
            $step
        }
        return [Maester.Engine.Backup.Restore.MtRestoreStepResult[]]@($list)
    }.GetNewClosure()
    $restoreHost
}
