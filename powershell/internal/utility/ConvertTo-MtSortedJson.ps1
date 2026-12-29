function ConvertTo-MtSortedJson {
    <#
    .SYNOPSIS
    Internal: Returns JSON with the keys of every object in the same order, so equal values give equal text.

    .DESCRIPTION
    A hashtable lists its keys in an order that differs between two PowerShell processes. The order of a list is kept.

    .EXAMPLE
    ConvertTo-MtSortedJson -Element ([System.Text.Json.JsonDocument]::Parse('{"b":1,"a":2}').RootElement)

    Returns {"a":2,"b":1}.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The parsed JSON.
        [Parameter(Mandatory)]
        [System.Text.Json.JsonElement] $Element
    )

    if ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Object) {
        $members = [System.Collections.Generic.SortedDictionary[string, string]]::new([System.StringComparer]::Ordinal)
        foreach ($member in $Element.EnumerateObject()) {
            $members[$member.Name] = (ConvertTo-Json -InputObject $member.Name -Compress) + ':' + (ConvertTo-MtSortedJson -Element $member.Value)
        }
        return '{' + ($members.Values -join ',') + '}'
    }
    if ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Array) {
        return '[' + (@(foreach ($item in $Element.EnumerateArray()) { ConvertTo-MtSortedJson -Element $item }) -join ',') + ']'
    }
    $Element.GetRawText()
}
