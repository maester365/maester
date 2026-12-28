function Get-MtServiceConnection {
    <#
    .SYNOPSIS
    Returns the REST connection Set-MtServiceToken kept for Exchange Online or Security & Compliance, or
    $null when there is none.

    .DESCRIPTION
    Throws when the kept token has expired, so a test reports why instead of a 401 from the service.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ExchangeOnline', 'SecurityCompliance', 'Teams', 'SharePointOnline')]
        [string] $Service
    )

    if (-not $__MtSession.ServiceTokens -or -not $__MtSession.ServiceTokens.ContainsKey($Service)) { return $null }
    $connection = $__MtSession.ServiceTokens[$Service]
    if ($connection.ExpiresOn -and $connection.ExpiresOn -le [datetimeoffset]::UtcNow) {
        throw "The $Service access token expired at $($connection.ExpiresOn.ToString('u')). Run Set-MtServiceToken again with a new token."
    }
    return $connection
}
