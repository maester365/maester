function Get-MtFabricTenantSettings {
    <#
    .SYNOPSIS
    Retrieves tenant settings from the Microsoft Fabric admin API.

    .DESCRIPTION
    Uses the Fabric connection established by Connect-Maester and returns the tenant setting records.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the full collection of Fabric tenant settings.')]
    [OutputType([object[]])]
    param()

    if ($__MtSession.FabricCache.ContainsKey('TenantSettings')) {
        return $__MtSession.FabricCache['TenantSettings']
    }

    $connection = $__MtSession.FabricConnection
    if ($null -eq $connection -or -not $connection.Connected -or -not $connection.AccessToken) {
        $detail = if ($connection -and $connection.FailureReason) { " $($connection.FailureReason)" } else { '' }
        throw "No Microsoft Fabric connection-held token is available.$detail Run Connect-Maester -Service Azure and retry."
    }
    if ($connection.ExpiresOn -and [datetimeoffset]$connection.ExpiresOn -le [datetimeoffset]::UtcNow) {
        throw 'The connection-held Microsoft Fabric access token has expired. Run Connect-Maester -Service Azure and retry.'
    }
    if ([string]::IsNullOrWhiteSpace($connection.ApiEndpoint)) {
        throw 'The Microsoft Fabric connection did not retain an API endpoint. Run Connect-Maester -Service Azure and retry.'
    }

    $requestUri = "$($connection.ApiEndpoint)/v1/admin/tenantsettings"
    $settings = [System.Collections.Generic.List[object]]::new()
    while (-not [string]::IsNullOrEmpty($requestUri)) {
        $response = Invoke-RestMethod -Method Get `
            -Uri $requestUri `
            -Authentication Bearer `
            -Token $connection.AccessToken `
            -ErrorAction Stop

        foreach ($setting in @($response.value)) {
            if ($null -ne $setting) {
                $settings.Add($setting)
            }
        }

        $requestUri = $response.continuationUri
    }

    $settings = $settings.ToArray()
    $__MtSession.FabricCache['TenantSettings'] = $settings
    return $settings
}
