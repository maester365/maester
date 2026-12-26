function ConvertTo-MtSecureString {
    <#
    .SYNOPSIS
    Wraps a token that Maester received in memory in a read-only SecureString, for the commands that keep it.
    #>
    [CmdletBinding()]
    [OutputType([securestring])]
    param(
        [Parameter(Mandatory)]
        [string] $Text
    )

    $secure = [securestring]::new()
    foreach ($character in $Text.ToCharArray()) { $secure.AppendChar($character) }
    $secure.MakeReadOnly()
    return $secure
}
