function Get-MtRestore {
    <#
    .SYNOPSIS
    Lists the restore plans in a Maester Backup store, or shows the steps of one with what has run.

    .DESCRIPTION
    Without -PlanId, returns one row per saved plan: when it was made, the snapshot it restores from, how many steps
    write to the tenant and how many are done. With -PlanId, returns the plan's steps with the last status the journal
    records for each, and the error of a step that failed.

    .EXAMPLE
    Get-MtRestore

    Lists the restore plans in ./maester-backup.

    .EXAMPLE
    Get-MtRestore -PlanId 20261227T043000Z-1a2b3c4d | Format-Table StepId, Action, Name, Status, Message

    Shows the steps of a plan and how far it got.

    .LINK
    https://maester.dev/docs/commands/Get-MtRestore
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The folder of the backup store. Defaults to ./maester-backup.
        [Parameter()]
        [string] $Path = './maester-backup',

        # The plan to show.
        [Parameter(ValueFromPipelineByPropertyName)]
        [string] $PlanId
    )

    process {
        $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not (Test-Path -LiteralPath $root -PathType Container)) {
            throw "There is no backup store in '$root'."
        }
        Write-Verbose "Reading the restore plans in '$root'."
        $store = Get-MtBackupStore -Path $root
        if ($PlanId) {
            $plan = [Maester.Engine.Backup.Restore.MtRestoreJournal]::LoadPlan($store, $PlanId)
            ConvertTo-MtRestorePlanRow -Plan $plan -State ([Maester.Engine.Backup.Restore.MtRestoreJournal]::StepStates($store, $PlanId))
            return
        }
        foreach ($id in [Maester.Engine.Backup.Restore.MtRestoreJournal]::ListPlans($store)) {
            $plan = [Maester.Engine.Backup.Restore.MtRestoreJournal]::LoadPlan($store, $id)
            $states = [Maester.Engine.Backup.Restore.MtRestoreJournal]::StepStates($store, $id)
            $writes = @($plan.Steps | Where-Object { $_.Action -in 'update', 'create', 'undelete', 'children', 'remove' })
            $done = @($writes | Where-Object { $states.ContainsKey($_.Id) -and $states[$_.Id].Status -in 'verified', 'done' }).Count
            $failed = @($writes | Where-Object { $states.ContainsKey($_.Id) -and $states[$_.Id].Status -in 'failed', 'verifyFailed' }).Count
            [pscustomobject]@{
                PSTypeName = 'Maester.RestorePlan'
                PlanId     = $plan.PlanId
                CreatedAt  = $plan.CreatedAt
                TenantId   = $plan.TenantId
                SnapshotId = $plan.SnapshotId
                Steps      = $plan.Steps.Count
                Writes     = $writes.Count
                Done       = $done
                Failed     = $failed
                Status     = if ($writes.Count -eq 0 -or $done -eq $writes.Count) { 'Done' } elseif ($failed) { 'Failed' } elseif ($states.Count) { 'Incomplete' } else { 'NotRun' }
            }
        }
    }
}
