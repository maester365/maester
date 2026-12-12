function Get-MtSocSafeMarkdown {
    <#
    .SYNOPSIS
    Escapes tenant-supplied text before inserting it into a Markdown table cell.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Text
    )

    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $escaped = $Text -replace '\r?\n', ' '
    $escaped = $escaped -replace '\|', '\|'
    $escaped = $escaped -replace '`', '\`'
    return $escaped.Trim()
}
