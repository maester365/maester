function Disconnect-MtGraph {
    <#
    .SYNOPSIS
    Disconnects Microsoft Graph without signing out of other services.

    .DESCRIPTION
    Disconnects Microsoft Graph when it was selected in Connect-Maester and removes
    its connection summary after a successful disconnect. Other sessions and caches
    remain available. Use Disconnect-Maester to sign out of all services.

    .EXAMPLE
    Disconnect-MtGraph

    .LINK
    https://maester.dev/docs/commands/Disconnect-MtGraph
    #>
    [CmdletBinding()]
    param()

    if ($__MtSession.Connections -contains 'Graph') {
        Write-Verbose -Message 'Disconnecting from Microsoft Graph.'
        try {
            Disconnect-MgGraph -ErrorAction Stop
            $__MtSession.Connections = @($__MtSession.Connections -ne 'Graph')
            $__MtSession.ConnectionSummary = @($__MtSession.ConnectionSummary | Where-Object { $_.Service -ne 'Microsoft Graph' })
        } catch {
            Write-Warning "Disconnect-MgGraph encountered an error: $($_.Exception.Message)"
        }
    }
}
