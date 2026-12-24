function Send-MtRunOutputEvent {
    <#
    .SYNOPSIS
    Internal: Sends what a test wrote with Write-MtTestOutput or Write-MtTestProgress to -OnEvent, as an output event.

    .DESCRIPTION
    The kind says what it is: title (a new box), text (lines of a log), status (a line that replaces the one
    before), error, or progress (the parts of Write-MtTestProgress). The test is the one that is running, or the
    family whose instances are being worked out.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Calls the script block of the caller only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('title', 'text', 'status', 'error', 'progress')]
        [string] $Kind,

        # The text, for every kind but progress. Escape sequences and control characters are removed.
        [Parameter()]
        [AllowEmptyString()]
        [string] $Text,

        # The progress, for the kind progress.
        [Parameter()]
        [Maester.Engine.MtOutputProgress] $Progress
    )

    $state = $__MtSession.RunEvents
    if (-not $state) { return }
    $data = [ordered]@{ testId = $state.TestId; kind = $Kind }
    if ($Kind -eq 'progress') {
        $group = {
            param($g)
            if ($null -ne $g) {
                [pscustomobject][ordered]@{
                    name = $g.Name; total = $g.Total; passed = $g.Passed; failed = $g.Failed; error = $g.Error
                    investigate = $g.Investigate; skipped = $g.Skipped; running = $g.Running
                }
            }
        }
        $data.progress = [pscustomobject][ordered]@{
            stage = $Progress.Stage; stageNumber = $Progress.StageNumber; stageCount = $Progress.StageCount; stages = [string[]]@($Progress.Stages)
            completed = $Progress.Completed; total = $Progress.Total; failed = $Progress.Failed; running = $Progress.Running
            current = [string[]]@($Progress.Current); status = $Progress.Status
            items = [object[]]@(foreach ($i in $Progress.Items) {
                    [pscustomobject][ordered]@{ id = $i.Id; title = $i.Title; status = $i.Status; detail = $i.Detail; seconds = $(if ($i.Seconds -ge 0) { $i.Seconds }) }
                })
            results = & $group $Progress.Results
            groups = [object[]]@(foreach ($g in $Progress.Groups) { & $group $g })
            groupLabel = $Progress.GroupLabel
        }
    } else {
        $lines = foreach ($line in ($Text -split '\r?\n')) {
            # A carriage return goes back to the start of the line: keep what comes after it, as the console does.
            $clean = [Maester.Engine.MtConsoleRenderer]::OutputText($line.Substring($line.LastIndexOf([char]13) + 1))
            if ($clean.Trim()) { $clean }
        }
        if (-not $lines) { return }
        $data.text = @($lines) -join "`n"
    }
    Send-MtRunEvent 'output' $data
}
