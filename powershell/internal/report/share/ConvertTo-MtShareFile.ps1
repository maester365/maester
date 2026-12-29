function ConvertTo-MtShareFile {
    <#
    .SYNOPSIS
    Encrypts a report, and the tenant's configuration when given, to a share code, in the .maestershare format that Maester Pro opens.

    .DESCRIPTION
    The file is MSHR, a version byte, the header's length (big-endian) and JSON header, a 12-byte nonce, the
    AES-256-GCM ciphertext of the Brotli-compressed JSON content, and the 16-byte tag. Everything before the
    nonce is the associated data. The key comes from ECDH between a one-off key made here and the code's key,
    through HKDF-SHA256 with both public keys as the salt and the request ID in the info. The content repeats
    the header, so a header copied from another file can't change what the consultant sees.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The code to lock to, from ConvertFrom-MtShareCode.
        [Parameter(Mandatory)]
        [pscustomobject] $Code,

        # The report's HTML.
        [Parameter(Mandatory)]
        [string] $Html,

        # The report's tenant and date, from Get-MtHtmlReportSource.
        [Parameter(Mandatory)]
        [pscustomobject] $Source,

        # When the report is locked.
        [Parameter(Mandatory)]
        [System.DateTimeOffset] $CreatedAt,

        # When the report can no longer be opened.
        [Parameter(Mandatory)]
        [System.DateTimeOffset] $ExpiresAt,

        # The tenant's configuration as JSON, from [Maester.Engine.Backup.Share.MtBackupShare]::ToJson. The report alone when left out.
        [Parameter()]
        [string] $Configuration
    )

    $ErrorActionPreference = 'Stop'
    $fileId = [System.Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(16)).ToLowerInvariant()
    $created = $CreatedAt.ToString('o', [cultureinfo]::InvariantCulture)
    $expires = $ExpiresAt.ToString('o', [cultureinfo]::InvariantCulture)
    $utf8 = [System.Text.UTF8Encoding]::new($false)

    $contentText = ConvertTo-Json -Compress -InputObject ([ordered]@{
            requestId      = $Code.RequestId
            fileId         = $fileId
            recipientName  = $Code.Name
            recipientEmail = $Code.Email
            tenantName     = $Source.TenantName
            runStartedAt   = if ($Source.ExecutedAt) { $Source.ExecutedAt.ToString('o', [cultureinfo]::InvariantCulture) } else { $null }
            createdAt      = $created
            expiresAt      = $expires
            html           = $Html
            tenantId       = $Source.TenantId
        })
    # The configuration is JSON already, and can be large: it goes in as the last property, as it is.
    if ($Configuration) { $contentText = $contentText.Substring(0, $contentText.Length - 1) + ',"configuration":' + $Configuration + '}' }
    $contentJson = $utf8.GetBytes($contentText)
    $buffer = [System.IO.MemoryStream]::new()
    $brotli = [System.IO.Compression.BrotliStream]::new($buffer, [System.IO.Compression.CompressionLevel]::Optimal, $true)
    try { $brotli.Write($contentJson, 0, $contentJson.Length) } finally { $brotli.Dispose() }
    $content = $buffer.ToArray()
    # What Maester Pro accepts: a 64 MB file that holds at most 256 MB.
    if ($contentJson.Length -gt 256MB -or $content.Length -gt 63MB) {
        if ($Configuration) { throw 'The report and the tenant configuration are too big to lock as one file. Lock the report without the backup, or leave out users and devices.' }
        throw 'This report is too big to lock as a file.'
    }

    $sender = $null
    $recipient = $null
    [byte[]] $secret = @()
    [byte[]] $key = @()
    try {
        $sender = [System.Security.Cryptography.ECDiffieHellman]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
        $point = $sender.ExportParameters($false).Q
        [byte[]] $senderPublic = @([byte]4) + $point.X + $point.Y
        $recipient = Import-MtSharePublicKey -PublicKey $Code.PublicKey

        $header = $utf8.GetBytes((ConvertTo-Json -Compress -InputObject ([ordered]@{
                        requestId = $Code.RequestId
                        fileId    = $fileId
                        senderKey = [System.Convert]::ToBase64String($senderPublic)
                        createdAt = $created
                        expiresAt = $expires
                    })))
        [byte[]] $length = [System.BitConverter]::GetBytes([int]$header.Length)
        if ([System.BitConverter]::IsLittleEndian) { [array]::Reverse($length) }
        [byte[]] $prefix = [System.Text.Encoding]::ASCII.GetBytes('MSHR') + [byte]1 + $length + $header

        $secret = $sender.DeriveRawSecretAgreement($recipient.PublicKey)
        [byte[]] $salt = [System.Security.Cryptography.SHA256]::HashData([byte[]]($senderPublic + $Code.PublicKey))
        $info = $utf8.GetBytes("maester-desktop share v1 $($Code.RequestId)")
        $key = [System.Security.Cryptography.HKDF]::DeriveKey([System.Security.Cryptography.HashAlgorithmName]::SHA256, $secret, 32, $salt, $info)

        $nonce = [System.Security.Cryptography.RandomNumberGenerator]::GetBytes(12)
        $encrypted = [byte[]]::new($content.Length)
        $tag = [byte[]]::new(16)
        $aes = [System.Security.Cryptography.AesGcm]::new($key, 16)
        try { $aes.Encrypt($nonce, $content, $encrypted, $tag, $prefix) } finally { $aes.Dispose() }
    } finally {
        [array]::Clear($secret, 0, $secret.Length)
        [array]::Clear($key, 0, $key.Length)
        if ($sender) { $sender.Dispose() }
        if ($recipient) { $recipient.Dispose() }
    }

    $file = [System.IO.MemoryStream]::new()
    foreach ($part in $prefix, $nonce, $encrypted, $tag) { $file.Write($part, 0, $part.Length) }
    [pscustomobject]@{
        Content     = $file.ToArray()
        CheckNumber = Get-MtShareKeyNumber -PublicKey $senderPublic
    }
}
