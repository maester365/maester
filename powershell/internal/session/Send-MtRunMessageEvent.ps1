function Send-MtRunMessageEvent {
    <#
    .SYNOPSIS
    Internal: Sends the warnings and errors that Invoke-Maester wrote since the last event as log events.

    .DESCRIPTION
    Invoke-Maester collects the records its Write-Warning and Write-Error calls write (see
    Get-MtDashboardMessageDefault) and puts the lists in $__MtSession.RunEvents.Messages. Send-MtRunEvent calls
    this before each event. The lists belong to the dashboard, which writes them once the screen is back, so
    they are read and not emptied.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Calls the script block of the caller only.')]
    [CmdletBinding()]
    param()

    $state = $__MtSession.RunEvents
    $lists = $state.Messages
    # Not while the messages are sent: Send-MtRunEvent would come back here.
    $state.Messages = $null
    try {
        foreach ($list in $lists) {
            # Only the records there now: a callback that warns on each log event would otherwise never let this end.
            $count = $list.Records.Count
            while ($list.Read -lt $count) {
                $record = $list.Records[$list.Read]
                $list.Read++
                $text = if ($record -is [System.Management.Automation.ErrorRecord]) { [string]$record.Exception.Message } else { [string]$record.Message }
                if ($text) { Send-MtRunEvent 'log' ([ordered]@{ level = $list.Level; message = $text; testId = $state.TestId }) }
            }
        }
    } finally {
        $state.Messages = $lists
    }
}
