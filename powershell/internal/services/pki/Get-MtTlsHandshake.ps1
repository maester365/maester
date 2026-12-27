function Get-MtTlsHandshake {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [uri] $Endpoint,
        [string] $OpenSslPath = 'openssl',
        [string] $TrustedCaFile,
        [ValidateRange(1, 60)] [int] $MaximumHandshakeSeconds = 10
    )

    if ($Endpoint.Scheme -ne 'https' -or -not $Endpoint.DnsSafeHost -or $Endpoint.UserInfo -or
        $Endpoint.Query -or $Endpoint.Fragment -or $Endpoint.AbsolutePath -ne '/') {
        throw 'Endpoints must be explicit HTTPS origins without credentials, paths or query strings.'
    }
    $command = Get-Command -Name $OpenSslPath -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $command.Source
    $start.UseShellExecute = $false
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $port = $Endpoint.Port
    $hostName = $Endpoint.DnsSafeHost
    $connectHost = if ($hostName.Contains(':')) { "[$hostName]" } else { $hostName }
    foreach ($argument in @('s_client', '-connect', "${connectHost}:$port", '-servername', $hostName,
            '-verify_return_error', '-tls1_3', '-brief', '-groups',
            'X25519MLKEM768:SecP256r1MLKEM768:SecP384r1MLKEM1024:X25519:P-256:P-384')) {
        $start.ArgumentList.Add($argument)
    }
    $ip = $null
    $verifyOption = if ([Net.IPAddress]::TryParse($hostName, [ref]$ip)) { '-verify_ip' } else { '-verify_hostname' }
    $start.ArgumentList.Add($verifyOption)
    $start.ArgumentList.Add($hostName)
    if ($TrustedCaFile) {
        $start.ArgumentList.Add('-CAfile')
        $start.ArgumentList.Add((Resolve-Path -LiteralPath $TrustedCaFile -ErrorAction Stop).Path)
    }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $start
    try {
        $null = $process.Start()
        $output = $process.StandardOutput.ReadToEndAsync()
        $errorOutput = $process.StandardError.ReadToEndAsync()
        $process.StandardInput.Close()
        if (-not $process.WaitForExit($MaximumHandshakeSeconds * 1000)) {
            $process.Kill($true)
            $process.WaitForExit()
            throw "TLS handshake timed out for '$($Endpoint.Authority)'."
        }
        $text = $output.GetAwaiter().GetResult() + $errorOutput.GetAwaiter().GetResult()
        if ($process.ExitCode -ne 0 -or $text -notmatch '(?m)^Verification: OK\s*$') {
            throw "No verified TLS 1.3 handshake for '$($Endpoint.Authority)'. Verify endpoint availability, certificate trust, hostname and OpenSSL 3.5+ hybrid-group support."
        }
        $group = [regex]::Match($text, '(?m)^Negotiated TLS1\.3 group:\s*(\S+)').Groups[1].Value
        if (-not $group) { $group = [regex]::Match($text, '(?m)^Peer Temp Key:\s*([^,\r\n]+)').Groups[1].Value }
        if (-not $group) { throw 'OpenSSL did not report a negotiated TLS 1.3 group.' }
        $signature = [regex]::Match($text, '(?m)^Signature type:\s*(\S+)').Groups[1].Value
        [pscustomobject]@{
            Endpoint = $Endpoint.AbsoluteUri
            Protocol = 'TLSv1.3'
            Group = $group
            HybridKeyExchange = $group -in 'X25519MLKEM768', 'SecP256r1MLKEM768', 'SecP384r1MLKEM1024'
            HandshakeSignature = if ($signature) { $signature } else { 'Not reported' }
            Verified = $true
        }
    } finally { $process.Dispose() }
}
