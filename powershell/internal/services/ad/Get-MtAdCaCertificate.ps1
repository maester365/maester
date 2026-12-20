function Get-MtAdCaCertificate {
    [CmdletBinding()]
    param()

    $configuration = Get-MtAdPkiConfiguration
    foreach ($ca in $configuration.EnterpriseCAs) {
        $raw = Get-MtPkiProperty $ca 'cACertificate'
        if ($null -eq $raw) { throw "Enterprise CA '$($ca.name)' has no published certificate data." }
        $certificates = [Collections.Generic.List[object]]::new()
        if ($raw -is [byte[]] -or $raw -is [string] -or ($raw -is [array] -and $raw.Count -gt 0 -and $raw[0] -is [byte])) {
            $certificates.Add($raw)
        } else {
            foreach ($value in $raw) { $certificates.Add($value) }
        }
        foreach ($value in $certificates) {
            $metadata = ConvertTo-MtCertificateMetadata $value
            [pscustomobject]@{
                Name = $ca.name; Id = $metadata.Thumbprint
                Certificate = $metadata
            }
        }
    }
}
