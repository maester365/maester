function Send-MtRunEvent {
    <#
    .SYNOPSIS
    Internal: Gives the -OnEvent script block of the current Invoke-Maester run one event.

    .DESCRIPTION
    Numbers the event, adds the format version, its type and the time, and calls the caller's script block with
    it, on the thread of the run. Without -OnEvent there is no $__MtSession.RunEvents and this returns at once;
    code that would have to work out the data of an event checks $__MtSession.RunEvents first.

    The script block belongs to the caller and must not be able to change or break the run:
    - What it returns is dropped, and what it writes to the host is written when the console can show it.
    - When it throws, the run goes on without events, and Invoke-Maester warns about it once at the end.
    - Events that are caused by the script block itself (it calls a Maester command) are not sent.

    The event types and their fields are public: see website/docs/configuration/run-events.md. A field or type
    can be added; one that exists does not change or go away without a new version number (v).

    .EXAMPLE
    Send-MtRunEvent 'phase' @{ name = 'Results' }

    Tells the caller of the run that the results are being put together.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Calls the script block of the caller only.')]
    [CmdletBinding()]
    param(
        # The type of the event, such as test.finished.
        [Parameter(Mandatory, Position = 0)]
        [string] $Type,

        # The fields of the event. Use an ordered dictionary to keep them in order.
        [Parameter(Position = 1)]
        [System.Collections.IDictionary] $Data
    )

    $state = $__MtSession.RunEvents
    if (-not $state -or $state.Failure -or $state.Sending) { return }

    # The warnings and errors of the run since the last event come first, so the order is the order of the run.
    foreach ($list in $state.Messages) {
        if ($list.Read -lt $list.Records.Count) { Send-MtRunMessageEvent; break }
    }

    # A run sends thousands of events, so this and Send-MtRunRequestEvent stay lean.
    $runEvent = [ordered]@{ v = 1; seq = $state.Sequence + 1; type = $Type; time = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ') }
    if ($Data) { foreach ($field in $Data.GetEnumerator()) { $runEvent[$field.Key] = $field.Value } }

    $state.Sending = $true
    try {
        # The loop contains a stray break or continue in the script block: without it, that would end a loop of the
        # run. The assignment is around the loop, because a break skips one inside it and the output would then go
        # to the caller, such as a function that returns the data of a request.
        $output = @(do {
                & $state.Script ([pscustomobject]$runEvent) 2>&1 3>$null 4>$null 5>$null 6>&1
            } while ($false))
        $state.Sequence++
        foreach ($record in $output) {
            if ($record -is [System.Management.Automation.ErrorRecord]) {
                if (-not $state.Error) { $state.Error = "$Type (event $($state.Sequence)): $($record.Exception.Message)" }
            } elseif ($record -is [System.Management.Automation.InformationRecord]) {
                # Write-Host in the script block. In a test it would be kept with the result of the test.
                if ($script:__MtConsoleRenderer -and $script:__MtConsoleRenderer.IsFullScreen) { Add-MtDeferredOutput -Line ([string]$record) }
                else { Write-MtHostLine ([string]$record) }
            }
        }
    } catch [System.Management.Automation.PipelineStoppedException] {
        throw
    } catch {
        $state.Failure = "$Type (event $($runEvent.seq)): $($_.Exception.Message)"
    } finally {
        $state.Sending = $false
    }
}
