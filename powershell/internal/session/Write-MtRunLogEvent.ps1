function Write-MtRunLogEvent {
    <#
    .SYNOPSIS
    Internal: Sends a message about the run to -OnEvent, as a log event of level info.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [AllowEmptyString()]
        [string] $Message
    )

    $state = $__MtSession.RunEvents
    # The same status is often written again to keep it on the screen.
    if (-not $state -or -not $Message -or $Message -eq $state.LastLog) { return }
    $state.LastLog = $Message
    Send-MtRunEvent 'log' ([ordered]@{ level = 'info'; message = $Message; testId = $null })
}
