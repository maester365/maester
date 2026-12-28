function ConvertFrom-MtBackupServiceHashtable {
    <#
    .SYNOPSIS
    Internal: Turns the hashtables in an object the Exchange Online or Security & Compliance admin API sent into JSON
    objects, for the backup.

    .DESCRIPTION
    The admin API sends a hashtable (such as a sensitive information type's AllLocalizedNames) as a list of
    {"_key": ..., "_value": ...} entries, in an order that changes from one read to the next. The module turns them
    into hashtables (ConvertFrom-MtServiceJson does the same); for the backup each becomes a JSON object of its keys
    and values, so two reads of the same setting store the same object. A list is taken for a hashtable when it has at
    least one entry and every entry is an object with exactly the properties _key and _value, and no key repeats.
    Works through the whole object, in place, and returns the node (a new one when the node itself was such a list).

    .EXAMPLE
    ConvertFrom-MtBackupServiceHashtable -Node ([System.Text.Json.Nodes.JsonNode]::Parse('[{"_key":"b","_value":1},{"_key":"a","_value":2}]'))

    Returns {"a":2,"b":1}.
    #>
    [CmdletBinding()]
    [OutputType([System.Text.Json.Nodes.JsonNode])]
    param(
        # The node to convert.
        [Parameter(Mandatory)]
        [AllowNull()]
        [System.Text.Json.Nodes.JsonNode] $Node
    )

    if ($Node -is [System.Text.Json.Nodes.JsonArray]) {
        $entries = [System.Collections.Generic.SortedDictionary[string, object]]::new([System.StringComparer]::Ordinal)
        $isHashtable = $Node.Count -gt 0
        foreach ($item in $Node) {
            $entryKey = $null
            if ($item -isnot [System.Text.Json.Nodes.JsonObject] -or $item.Count -ne 2 -or -not $item.ContainsKey('_value') -or
                -not $item.TryGetPropertyValue('_key', [ref] $entryKey) -or $null -eq $entryKey -or
                $entryKey.GetValueKind() -ne [System.Text.Json.JsonValueKind]::String -or $entries.ContainsKey($entryKey.GetValue[string]())) {
                $isHashtable = $false
                break
            }
            $entries[$entryKey.GetValue[string]()] = $item['_value']
        }
        if ($isHashtable) {
            $object = [System.Text.Json.Nodes.JsonObject]::new()
            foreach ($pair in $entries.GetEnumerator()) {
                $value = if ($null -eq $pair.Value) { $null } else { ConvertFrom-MtBackupServiceHashtable -Node ([System.Text.Json.Nodes.JsonNode]::Parse($pair.Value.ToJsonString())) }
                $object[$pair.Key] = $value
            }
            Write-Output -InputObject $object -NoEnumerate
            return
        }
        for ($i = 0; $i -lt $Node.Count; $i++) {
            $item = $Node[$i]
            if ($item -is [System.Text.Json.Nodes.JsonArray] -or $item -is [System.Text.Json.Nodes.JsonObject]) {
                $converted = ConvertFrom-MtBackupServiceHashtable -Node $item
                if (-not [object]::ReferenceEquals($converted, $item)) { $Node[$i] = $converted }
            }
        }
    } elseif ($Node -is [System.Text.Json.Nodes.JsonObject]) {
        $names = @(foreach ($property in $Node) { $property.Key })
        foreach ($name in $names) {
            $child = $Node[$name]
            if ($child -is [System.Text.Json.Nodes.JsonArray] -or $child -is [System.Text.Json.Nodes.JsonObject]) {
                $converted = ConvertFrom-MtBackupServiceHashtable -Node $child
                if (-not [object]::ReferenceEquals($converted, $child)) { $Node[$name] = $converted }
            }
        }
    }
    Write-Output -InputObject $Node -NoEnumerate
}
