function Get-MtBackupRestConnection {
    <#
    .SYNOPSIS
    Internal: Whether the session can read a REST catalogue endpoint, and the address and token it reads it with.

    .DESCRIPTION
    The three REST endpoints Backup-MtTenant reads come from Connect-Maester -Service Azure:

    - azureResourceManager: an Az context (Get-AzContext); its Resource Manager address. Invoke-AzRest holds the token.
    - fabric: the session's Microsoft Fabric connection, its admin API address and token.
    - powerPlatform: the session's Power Platform admin API connection, its address and token.

    Returns Endpoint, Name (the connection's name for messages: Azure, Microsoft Fabric, Power Platform), Connected,
    Reason (why it is not connected), BaseUri, Token (a SecureString, for fabric and powerPlatform) and TenantId (the
    tenant the connection is for, when it says). An expired token
    counts as connected: each type then reports the expiry as its gap, as a Graph read would.

    .EXAMPLE
    (Get-MtBackupRestConnection -Endpoint fabric).Connected

    Returns $true when Connect-Maester -Service Azure got a Microsoft Fabric token.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The endpoint a REST catalogue entry names.
        [Parameter(Mandatory)]
        [string] $Endpoint
    )

    $result = [pscustomobject]@{ Endpoint = $Endpoint; Name = $Endpoint; Connected = $false; Reason = $null; BaseUri = $null; Token = $null; TenantId = $null }
    switch ($Endpoint) {
        'azureResourceManager' {
            $result.Name = 'Azure'
            $context = $null
            try { $context = Get-AzContext -ErrorAction Stop } catch { Write-Verbose "Backup: Get-AzContext failed: $($_.Exception.Message)" }
            if (-not $context -or -not $context.Account) {
                $result.Reason = 'the session has no Azure connection. Connect with Connect-Maester -Service Azure.'
                break
            }
            $address = [string]$context.Environment.ResourceManagerUrl
            if ([string]::IsNullOrWhiteSpace($address)) { $address = 'https://management.azure.com/' }
            $result.BaseUri = $address.TrimEnd('/')
            $result.TenantId = if ($context.Tenant) { [string]$context.Tenant.Id } else { $null }
            $result.Connected = $true
        }
        { $_ -in 'fabric', 'powerPlatform' } {
            $connection = if ($Endpoint -eq 'fabric') { $__MtSession.FabricConnection } else { $__MtSession.PowerPlatformConnection }
            $result.Name = if ($Endpoint -eq 'fabric') { 'Microsoft Fabric' } else { 'Power Platform' }
            if (-not $connection -or -not $connection.Connected -or -not $connection.AccessToken) {
                $why = if ($connection -and $connection.FailureReason) { " ($($connection.FailureReason))" } else { '' }
                $result.Reason = "the session has no $($result.Name) token$why. Connect with Connect-Maester -Service Azure."
                break
            }
            $address = if ($Endpoint -eq 'fabric') { [string]$connection.ApiEndpoint } else { [string]$connection.ApiBaseUri }
            if ([string]::IsNullOrWhiteSpace($address)) {
                $result.Reason = "the $($result.Name) connection has no API address. Connect with Connect-Maester -Service Azure."
                break
            }
            # Connect-Maester keeps the token as a SecureString.
            $token = $connection.AccessToken
            if ($token -isnot [securestring]) {
                $result.Reason = "the $($result.Name) connection's token is not a SecureString. Connect with Connect-Maester -Service Azure."
                break
            }
            $result.BaseUri = $address.TrimEnd('/')
            $result.Token = $token
            $result.TenantId = if ($connection.PSObject.Properties['TenantId']) { [string]$connection.TenantId } else { $null }
            $result.Connected = $true
        }
        default {
            $result.Reason = "Backup-MtTenant does not read the '$Endpoint' endpoint yet."
        }
    }
    $result
}
