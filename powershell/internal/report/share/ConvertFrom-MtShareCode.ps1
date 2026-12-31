function ConvertFrom-MtShareCode {
    <#
    .SYNOPSIS
    Reads a Maester Pro share code: who it is for, its public key and its safety number.

    .DESCRIPTION
    A share code is MSHARE1- and the base64url of a JSON object with the request's ID, a one-time P-256 public
    key (an uncompressed point) and the name and email the consultant typed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The code as pasted. White space in it is ignored.
        [Parameter(Mandatory)]
        [string] $ShareCode
    )

    $problem = "That isn't a share code. Ask for the code again and paste all of it: it starts with MSHARE1-."
    $typed = $ShareCode -replace '\s', ''
    if ($typed.Length -gt 1024 -or $typed -notmatch '^MSHARE1-(?<body>[A-Za-z0-9_-]+)$') { throw $problem }

    try {
        $body = $Matches.body.Replace('-', '+').Replace('_', '/')
        $body = $body.PadRight($body.Length + (4 - $body.Length % 4) % 4, '=')
        $wire = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($body)) | ConvertFrom-Json
        [byte[]] $publicKey = [System.Convert]::FromBase64String([string]$wire.key)
        # Throws when the bytes are not a point on the curve.
        (Import-MtSharePublicKey -PublicKey $publicKey).Dispose()
    } catch {
        throw $problem
    }

    $name = ([string]$wire.name).Trim()
    $email = ([string]$wire.email).Trim()
    if ([string]$wire.requestId -cnotmatch '^[0-9a-f]{32}\z' -or $name.Length -lt 1 -or $name.Length -gt 100 -or $email.Length -gt 254 -or "$name$email" -match '\p{C}') {
        throw $problem
    }

    [pscustomobject]@{
        RequestId    = [string]$wire.requestId
        PublicKey    = $publicKey
        Name         = $name
        Email        = if ($email) { $email } else { $null }
        SafetyNumber = Get-MtShareKeyNumber -PublicKey $publicKey
    }
}
