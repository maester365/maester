function Test-AdsecFolder {
    <#
    .SYNOPSIS
    Returns $true when a folder (a UNC path included) can be opened.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string] $Path
    )

    try {
        return [bool](Get-Item -LiteralPath $Path -Force -ErrorAction Stop).PSIsContainer
    } catch {
        return $false
    }
}
