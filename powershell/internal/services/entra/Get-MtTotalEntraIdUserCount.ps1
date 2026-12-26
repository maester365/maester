function Get-MtTotalEntraIdUserCount {
    <#
    .SYNOPSIS
    Returns the total number of users from the Microsoft Graph API.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param ()

    $requestClock = if ($__MtSession.RunEvents) { [System.Diagnostics.Stopwatch]::StartNew() }
    $answered = $false
    try {
        $result = Invoke-MtGraphTransport -Uri '/beta/users?$count=true' -Headers @{"ConsistencyLevel" = "eventual" }
        $answered = $true
    } finally {
        if ($requestClock) { Send-MtRunRequestEvent -Service Graph -Path '/beta/users?$count=true' -Status $(if ($answered) { 200 }) -Failed:(-not $answered) -Clock $requestClock }
    }
    $TotalUserCount = $result.'@odata.count'

    return $TotalUserCount
}
