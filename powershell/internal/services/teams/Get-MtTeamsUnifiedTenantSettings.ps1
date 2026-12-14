function Get-MtTeamsUnifiedTenantSettings {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The Teams API returns a collection of settings.')]
    param()

    $accessToken = $__MtSession.TeamsUnifiedSettingsAccessToken
    if ([string]::IsNullOrWhiteSpace([string]$accessToken) -or
        $__MtSession.TeamsEnvironmentName -in @('TeamsChina', 'TeamsGCCH', 'TeamsDOD')) {
        return $null
    }

    $cacheKey = 'UnifiedAppSettings'
    if ($__MtSession.TeamsCache.ContainsKey($cacheKey)) {
        return $__MtSession.TeamsCache[$cacheKey]
    }

    try {
        $response = Invoke-RestMethod `
            -Uri 'https://substrate.office.com/AdminAppCatalog/ps/v2/admin/unifiedApp/settings' `
            -Method Get `
            -Headers @{ Authorization = "Bearer $accessToken" } `
            -ErrorAction Stop
    } catch {
        Write-Warning "Teams unified app settings could not be retrieved. CISA Teams app checks will use legacy app permission policies. $($_.Exception.Message)"
        $__MtSession.TeamsCache[$cacheKey] = $null
        return $null
    }

    if ($null -eq $response) {
        $__MtSession.TeamsCache[$cacheKey] = $null
        return $null
    }
    $settings = if ($response.PSObject.Properties['value']) {
        @($response.value)
    } else {
        @($response)
    }

    foreach ($setting in $settings) {
        if ($null -eq $setting -or
            $null -eq $setting.PSObject.Properties['SettingName'] -or
            $null -eq $setting.PSObject.Properties['SettingValue']) {
            throw 'The Teams unified app settings API returned a setting without SettingName or SettingValue.'
        }
    }

    $__MtSession.TeamsCache[$cacheKey] = $settings
    return $settings
}
