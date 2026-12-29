
function Get-AdsecEntryValue {
    <#
    .SYNOPSIS
    Returns the first value of an attribute of a raw SearchResultEntry as a string, or '' when it has none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [System.DirectoryServices.Protocols.SearchResultEntry] $Entry,
        [Parameter(Mandatory)] [string] $Name
    )

    $attribute = $Entry.Attributes[$Name]
    if ($attribute -and $attribute.Count -gt 0) { return [string]$attribute[0] }
    return ''
}
