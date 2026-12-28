function ConvertFrom-MtServiceJsonNode {
    <#
    .SYNOPSIS
    Converts one value of an Exchange Online or Security & Compliance REST response, typing it by its
    annotation. Used by ConvertFrom-MtServiceJson.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]], [hashtable], [string], [bool], [datetime], [decimal], [guid], [int16], [int32], [int64], [uint32], [uint64], [timespan])]
    param(
        [Parameter()] [AllowNull()] [object] $Node,
        [Parameter()] [AllowNull()] [string] $Type
    )

    if ($null -eq $Node) { return $null }

    if ($Node -is [System.Array] -or $Node -is [System.Collections.IList]) {
        $items = @($Node)
        $isHashtable = $items.Count -gt 0
        foreach ($item in $items) {
            if ($item -isnot [pscustomobject] -or -not $item.PSObject.Properties['_key']) { $isHashtable = $false; break }
        }
        if ($isHashtable) {
            $table = [ordered]@{}
            foreach ($item in $items) {
                $valueType = $item.PSObject.Properties['_value@data.type'].Value
                if (-not $valueType) { $valueType = $item.PSObject.Properties['_value@odata.type'].Value }
                $table[[string]$item._key] = ConvertFrom-MtServiceJsonNode -Node $item._value -Type $valueType
            }
            return [hashtable]$table
        }
        $list = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $items) { $list.Add((ConvertFrom-MtServiceJsonNode -Node $item)) }
        return , $list.ToArray()
    }

    if ($Node -is [pscustomobject]) {
        $result = [ordered]@{}
        $props = $Node.PSObject.Properties
        foreach ($prop in $props) {
            if ($prop.Name.Contains('@')) { continue }
            $propType = $props["$($prop.Name)@data.type"].Value
            if (-not $propType) { $propType = $props["$($prop.Name)@odata.type"].Value }
            $result[$prop.Name] = ConvertFrom-MtServiceJsonNode -Node $prop.Value -Type $propType
        }
        return [pscustomobject]$result
    }

    if ($Type) {
        try {
            switch -Regex ($Type) {
                '^(#Duration|System\.TimeSpan)$' {
                    if ($Node -is [string]) { return [System.Xml.XmlConvert]::ToTimeSpan($Node) }
                }
                '^(#Guid|System\.Guid)$' { return [guid]$Node }
                '^System\.DateTime$' {
                    if ($Node -is [datetime]) { return $Node }
                    return [datetime]::Parse([string]$Node, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)
                }
                '^(#Int16|System\.Int16)$' { return [int16]$Node }
                '^System\.Int32$' { return [int32]$Node }
                '^(#Int64|System\.Int64)$' { return [int64]$Node }
                '^System\.UInt32$' { return [uint32]$Node }
                '^System\.UInt64$' { return [uint64]$Node }
                '^(#Decimal|System\.Decimal)$' {
                    if ($Node -is [string]) { return [decimal]::Parse($Node, [cultureinfo]::InvariantCulture) }
                }
            }
        } catch {
            Write-Verbose "Kept '$Node' as sent: it is not a valid $Type."
        }
    }
    return $Node
}
