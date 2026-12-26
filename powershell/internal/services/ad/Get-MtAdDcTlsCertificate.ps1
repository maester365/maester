function Get-MtAdDcTlsCertificate {
    [CmdletBinding()]
    param(
        [ValidateRange(1, 60)] [int] $MaximumHandshakeSeconds = 10
    )

    $state = Get-MtADDomainState -Categories DomainControllers
    $controllers = @(Get-MtPkiProperty $state 'DomainControllers')
    if ($controllers.Count -eq 0) { throw 'The connected directory returned no domain controllers; LDAPS certificate coverage is unknown.' }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($controller in $controllers) {
        $server = [string]$controller.DnsHostName
        $errorMessage = $null
        $measurement = $null
        try {
            if ([string]::IsNullOrWhiteSpace($server)) { throw 'The discovered domain controller has no DNS host name.' }
            if (-not $seen.Add($server)) { continue }
            # Query the real LDAPS listener, with its DNS name used for certificate validation.
            $measurement = Get-MtTlsCertificate -Server $server -Port 636 -MaximumHandshakeSeconds $MaximumHandshakeSeconds
        } catch {
            # Keep every DC in the coverage report. A failed measurement is never treated as a compliant key.
            $errorMessage = $_.Exception.Message
        }
        [pscustomobject]@{
            Name = if ($server) { $server } else { [string]$controller.Name }
            Id = [string]$controller.DistinguishedName
            Certificate = if ($measurement) { $measurement.Certificate } else { $null }
            Protocol = if ($measurement) { $measurement.Protocol } else { $null }
            MeasurementError = $errorMessage
        }
    }
}
