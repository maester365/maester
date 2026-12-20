function Get-MtKeyVaultCertificate {
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()] [string[]] $VaultUris
    )

    if (-not $VaultUris) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'Set VaultUris in TestSettings.Parameters to the Key Vault HTTPS origins to audit. See https://maester.dev/docs/configuration/run-configuration.'
    }
    foreach ($origin in ($VaultUris | Select-Object -Unique)) {
        $vault = [uri]($origin.TrimEnd('/') + '/')
        $next = [uri]::new($vault, 'certificates?api-version=7.4')
        $visited = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        do {
            if (-not $visited.Add($next.AbsoluteUri)) { throw 'Key Vault returned a repeated certificate page.' }
            $page = Invoke-MtKeyVaultCertificateRead -Uri $next -VaultUri $vault
            $items = Get-MtPkiProperty $page 'value'
            foreach ($item in $items) {
                $id = [uri](Get-MtPkiProperty $item 'id')
                $request = [uri]($id.AbsoluteUri + '?api-version=7.4')
                $certificate = Invoke-MtKeyVaultCertificateRead -Uri $request -VaultUri $vault
                $enabled = Get-MtPkiProperty $certificate 'attributes.enabled'
                if ($enabled -isnot [bool]) { throw 'Key Vault certificate enabled state is not Boolean.' }
                if (-not $enabled) { continue }
                [pscustomobject]@{
                    Id = $id.AbsoluteUri; Name = $id.Segments[-1]
                    Certificate = ConvertTo-MtCertificateMetadata (Get-MtPkiProperty $certificate 'cer')
                    Policy = Get-MtPkiProperty $certificate 'policy'
                }
            }
            $next = if ($page.nextLink) { [uri]$page.nextLink } else { $null }
        } while ($null -ne $next)
    }
}
