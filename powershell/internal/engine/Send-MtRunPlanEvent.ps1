function Send-MtRunPlanEvent {
    <#
    .SYNOPSIS
    Internal: Sends the plan event of a run: the tests that will run, and those that already have a result.

    .DESCRIPTION
    Called by Invoke-MtNativePlan once the families are expanded, before the first test starts. The attributes
    are the ones a live view groups the tests by.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Calls the script block of the caller only.')]
    [CmdletBinding()]
    param(
        # The work items of the tests that will run.
        [Parameter()] [AllowEmptyCollection()] [object[]] $WorkItem = @(),

        # The result rows that were made without running a test (skipped, not selected or not valid).
        [Parameter()] [AllowEmptyCollection()] [object[]] $Row = @(),

        # The IDs of the rows that come from the checkpoint of the run (Invoke-Maester -CheckpointPath).
        [Parameter()] [AllowEmptyCollection()] [string[]] $SavedId = @()
    )

    $tests = foreach ($item in $WorkItem) {
        $test = $item.Tag.PlanRow.Test
        $instance = $item.Tag.Instance
        # A family instance can set its own attributes.
        $value = {
            param($name)
            $own = if ($null -ne $instance) { Get-MtInstanceValue -Instance $instance -Name $name }
            if ($null -ne $own) { $own } else { $test.$name }
        }
        [pscustomobject][ordered]@{
            id                 = [string]$item.Id
            title              = [string]$item.Title
            product            = [string](& $value 'Product')
            area               = [string](& $value 'Area')
            severity           = [string](& $value 'Severity')
            userImpact         = [string](& $value 'UserImpact')
            implementationCost = [string](& $value 'ImplementationCost')
            mitre              = [string[]]@((& $value 'Mitre') | Where-Object { $_ })
        }
    }
    # The tests that the selection leaves out (NotRun) are not part of the run: a view would only have to drop them.
    $savedIds = [System.Collections.Generic.HashSet[string]]::new($SavedId, [System.StringComparer]::OrdinalIgnoreCase)
    $decided = foreach ($r in $Row) {
        if ($r.Result -eq 'NotRun') { continue }
        [pscustomobject][ordered]@{
            id = [string]$r.Id; title = [string]$r.Title; product = [string]$r.Product; area = [string]$r.Area; severity = [string]$r.Severity
            result = [string]$r.Result; reasonCode = [string]$r.ReasonCode; reason = [string]$r.ReasonDetail
            saved = $savedIds.Contains([string]$r.Id)
        }
    }
    Send-MtRunEvent 'plan' ([ordered]@{ total = @($tests).Count; tests = [object[]]@($tests); decided = [object[]]@($decided) })
}
