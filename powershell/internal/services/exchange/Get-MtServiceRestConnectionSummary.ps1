function Get-MtServiceRestConnectionSummary {
    <#
    .SYNOPSIS
    Describes the REST connection Set-MtServiceToken kept, without its token, or returns $null when there is
    no usable one.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ExchangeOnline', 'SecurityCompliance', 'Teams', 'SharePointOnline')]
        [string] $Service
    )

    try {
        $connection = Get-MtServiceConnection -Service $Service
    } catch {
        Write-Verbose $_.Exception.Message
        return $null
    }
    if (-not $connection) { return $null }
    return [pscustomobject]@{
        Name         = "$Service (REST)"
        State        = 'Connected'
        IsEopSession = ($Service -eq 'SecurityCompliance')
        Organization = $connection.Organization
        TenantId     = $connection.TenantId
        ConnectionUri = $connection.BaseUri
        TokenExpiryTimeUTC = $connection.ExpiresOn
    }
}
