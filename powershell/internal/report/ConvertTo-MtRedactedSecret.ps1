function ConvertTo-MtRedactedSecret {
    <#
    .SYNOPSIS
    Removes access tokens from report text before it is written.

    .DESCRIPTION
    A safeguard for every report Maester writes: an error a test raises can carry an HTTP request, and with it an
    Authorization header, deep inside the object the results keep. This replaces the value after "Bearer " and any
    JSON Web Token (three base64url parts, the first starting eyJ) with a marker, so no results file holds a usable
    token, whichever service or helper raised the error.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyString()]
        [string] $Content
    )

    process {
        if ([string]::IsNullOrEmpty($Content)) { return $Content }
        # Backslashes before "_" count as part of a token: Markdown escapes "_" as "\_", and JSON escapes that backslash again.
        $redacted = [regex]::Replace($Content, 'eyJ(?:[A-Za-z0-9_-]|\\+_){8,}\\*\.(?:[A-Za-z0-9_-]|\\+_){8,}\\*\.(?:[A-Za-z0-9_-]|\\+_)*', '[redacted token]')
        # An opaque bearer value is long; "bearer tokens" in a description is not one.
        return [regex]::Replace($redacted, '(?i)(Bearer\s+)(?!\[redacted)(?:[A-Za-z0-9._~+/-]|\\+_){20,}=*', '$1[redacted token]')
    }
}
