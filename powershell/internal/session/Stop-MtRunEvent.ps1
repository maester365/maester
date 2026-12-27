function Stop-MtRunEvent {
    <#
    .SYNOPSIS
    Internal: Sends the last event of a run, run.finished, and warns when the -OnEvent script block failed.

    .DESCRIPTION
    Invoke-Maester calls this when the run is over, and again from its clean block, where it only does something
    for a run that returned early, failed or was stopped: that run gets a run.finished with completed = false.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Calls the script block of the caller and resets in-memory session state only.')]
    [CmdletBinding()]
    param(
        # The results of the run. Null when there are none.
        [Parameter()] [AllowNull()] [object] $MaesterResults,

        # The run got to its end.
        [Parameter()] [switch] $Completed
    )

    $state = $__MtSession.RunEvents
    if (-not $state) { return }
    # A script block that was interrupted while it handled an event can still be told that the run is over.
    $state.Sending = $false
    $state.TestId = $null
    try {
        Send-MtRunEvent 'run.finished' ([ordered]@{
                completed   = $Completed.IsPresent
                seconds     = [math]::Round($state.Clock.Elapsed.TotalSeconds, 3)
                total       = [int]$MaesterResults.TotalCount
                passed      = [int]$MaesterResults.PassedCount
                failed      = [int]$MaesterResults.FailedCount
                errors      = [int]$MaesterResults.ErrorCount
                investigate = [int]$MaesterResults.InvestigateCount
                skipped     = [int]$MaesterResults.SkippedCount
                notRun      = [int]$MaesterResults.NotRunCount
            })
    } finally {
        $__MtSession.RunEvents = $null
    }
    if ($state.Failure) { Write-Warning "The -OnEvent script block failed, so it got no more events of this run. $($state.Failure)" }
    elseif ($state.Error) { Write-Warning "The -OnEvent script block reported an error. The first one: $($state.Error)" }
}
