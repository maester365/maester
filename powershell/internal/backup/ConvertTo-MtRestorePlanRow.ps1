function ConvertTo-MtRestorePlanRow {
    <#
    .SYNOPSIS
    Internal: Turns the steps of a restore plan into one row each, with the journal's status when given.

    .DESCRIPTION
    New-MtRestorePlan and Get-MtRestore -PlanId return these rows. Each carries PlanId, so the rows can be piped to
    Invoke-MtRestore.

    .EXAMPLE
    ConvertTo-MtRestorePlanRow -Plan $plan

    Returns one row per step of the plan.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The plan (MtRestorePlan).
        [Parameter(Mandatory)]
        [object] $Plan,

        # The journal's state of each step (MtRestoreJournal.StepStates), when the plan has run.
        [Parameter()]
        [object] $State
    )

    foreach ($step in $Plan.Steps) {
        $entry = if ($State -and $State.ContainsKey($step.Id)) { $State[$step.Id] } else { $null }
        $row = [ordered]@{
            PSTypeName = 'Maester.RestoreStep'
            PlanId     = $Plan.PlanId
            StepId     = $step.Id
            Action     = $step.Action
            Type       = $step.Type
            Key        = $step.Key
            Name       = $step.Name
            Requested  = $step.Requested
            Needs      = $step.Needs
            Reason     = $step.Reason
            Properties = $step.Properties
            Only       = $step.Only
            Warnings   = $step.Warnings
            Risk       = $step.Risk
            Requests   = @($step.Requests | ForEach-Object { [pscustomobject]@{ Method = $_.Method; Path = $_.Path; Body = $_.Body } })
        }
        if ($State) {
            $row.Status = if ($entry) { $entry.Status } elseif ($step.Action -in 'noChange', 'blocked') { $step.Action } else { 'notRun' }
            $row.LiveKey = if ($entry -and $entry.NewKey) { $entry.NewKey } else { $step.LiveKey }
            $row.Message = if ($entry) { $entry.Message } else { $null }
            $row.HttpStatus = if ($entry -and $entry.HttpStatus) { $entry.HttpStatus } else { $null }
        }
        [pscustomobject]$row
    }
}
