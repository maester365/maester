function Invoke-MtKeyVaultCertificateRead {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [uri] $Uri,
        [Parameter(Mandatory)] [uri] $VaultUri
    )

    $context = Get-AzContext
    $suffix = $context.Environment.AzureKeyVaultDnsSuffix
    if (-not $suffix -or -not $context.Tenant.Id -or -not $context.Account.Id) { throw 'The Azure context does not identify a tenant, account and Key Vault endpoint.' }
    if ($VaultUri.Scheme -ne 'https' -or -not $VaultUri.IsDefaultPort -or $VaultUri.UserInfo -or
        $VaultUri.AbsolutePath -ne '/' -or $VaultUri.Query -or $VaultUri.Fragment -or
        -not $VaultUri.DnsSafeHost.EndsWith(".$suffix", [StringComparison]::OrdinalIgnoreCase)) {
        throw 'VaultUris must contain HTTPS vault origins in the connected Azure cloud.'
    }
    if ($Uri.Scheme -ne 'https' -or $Uri.Authority -ne $VaultUri.Authority -or $Uri.UserInfo -or
        $Uri.Fragment -or $Uri.AbsolutePath -notmatch '^/certificates(?:/|$)') {
        throw 'The Key Vault certificate response points outside the configured vault certificate API.'
    }
    $key = "KeyVault:$($context.Environment.Name):$($context.Tenant.Id):$($context.Account.Id):$($context.Subscription.Id):$($Uri.AbsoluteUri)"
    if ($__MtSession.PkiCache.ContainsKey($key)) { return $__MtSession.PkiCache[$key] }
    $response = Invoke-AzRestMethod -Method GET -Uri $Uri -ErrorAction Stop
    if ($response.StatusCode -ne 200) { throw "Key Vault certificate read failed with HTTP $($response.StatusCode): $($Uri.AbsolutePath)." }
    $body = $response.Content | ConvertFrom-Json -ErrorAction Stop
    if ($null -eq $body) { throw 'Key Vault returned an empty JSON response.' }
    $__MtSession.PkiCache[$key] = $body
    return $body
}
