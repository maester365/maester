function ConvertFrom-MtJwtPayload {
    <#
    .SYNOPSIS
    Reads the claims of a JSON Web Token without checking its signature.

    .DESCRIPTION
    Used only to read facts Maester needs about a token it was given, such as its tenant and expiry. The
    service that receives the token checks it. Returns $null when the text is not a JWT.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Token
    )

    $parts = $Token.Split('.')
    if ($parts.Count -lt 2) { return $null }
    $payload = $parts[1].Replace('-', '+').Replace('_', '/')
    switch ($payload.Length % 4) {
        2 { $payload += '==' }
        3 { $payload += '=' }
        1 { return $null }
    }
    try {
        $json = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($payload))
        return $json | ConvertFrom-Json -ErrorAction Stop
    } catch {
        return $null
    }
}
