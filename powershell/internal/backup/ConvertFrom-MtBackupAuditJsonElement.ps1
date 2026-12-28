function ConvertFrom-MtBackupAuditJsonElement {
    <#
    .SYNOPSIS
    Internal: The PowerShell value of one System.Text.Json element, for ConvertFrom-MtBackupAuditJsonText.

    .DESCRIPTION
    Objects become PSCustomObjects with their properties in order, lists become arrays, numbers become Int32, Int64
    or Double, strings stay strings, and true, false and null become $true, $false and $null.

    .EXAMPLE
    ConvertFrom-MtBackupAuditJsonElement -Element ([System.Text.Json.JsonDocument]::Parse('[1,"a"]').RootElement)

    Returns an array of 1 and 'a'.
    #>
    [CmdletBinding()]
    [OutputType([object], [object[]], [pscustomobject], [string], [bool], [int], [long], [double])]
    param(
        # The element to convert.
        [Parameter(Mandatory)]
        [System.Text.Json.JsonElement] $Element
    )

    switch ($Element.ValueKind) {
        'Object' {
            $properties = [ordered]@{}
            foreach ($property in $Element.EnumerateObject()) {
                $properties[$property.Name] = ConvertFrom-MtBackupAuditJsonElement -Element $property.Value
            }
            return [pscustomobject]$properties
        }
        'Array' {
            $items = [System.Collections.Generic.List[object]]::new()
            foreach ($item in $Element.EnumerateArray()) { $items.Add((ConvertFrom-MtBackupAuditJsonElement -Element $item)) }
            return , $items.ToArray()
        }
        'String' { return $Element.GetString() }
        'Number' {
            $int = 0
            $long = [long]0
            if ($Element.TryGetInt32([ref] $int)) { return $int }
            if ($Element.TryGetInt64([ref] $long)) { return $long }
            return $Element.GetDouble()
        }
        'True' { return $true }
        'False' { return $false }
        default { return $null }
    }
}
