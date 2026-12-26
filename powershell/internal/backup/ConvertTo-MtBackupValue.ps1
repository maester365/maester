function ConvertTo-MtBackupValue {
    <#
    .SYNOPSIS
    Internal: Copies a Graph response object into plain ordered dictionaries, arrays and values for the backup JSON.

    .DESCRIPTION
    Invoke-MtGraphRequest returns objects from the session cache. A backup adds its children to the object it stores,
    so it works on a deep copy and never changes the cached object another check reads.

    The copy also fixes what ConvertFrom-Json changed in the response, so the JSON written is the same on every
    computer: a date that Graph sent as text and ConvertFrom-Json turned into a DateTime is written back as ISO 8601
    text, in UTC (with Z) when it carried a zone, never in the time zone of the computer that ran the backup.

    With -RemoveAnnotation, the "@odata.context" that Invoke-MtGraphRequest adds to every item of a collection is
    left out of the top level, and so is the "<property>@odata.context" Graph adds beside a navigation property read
    with $expand (federatedIdentityCredentials@odata.context): they name the request, not the object. Other
    annotations, such as "@odata.type", are kept because a restore needs them.

    .EXAMPLE
    ConvertTo-MtBackupValue -InputObject $policy -RemoveAnnotation

    Returns an ordered dictionary copy of the policy without its @odata.context.
    #>
    [CmdletBinding()]
    [OutputType([object], [string], [object[]], [System.Collections.Specialized.OrderedDictionary])]
    param(
        # The value to copy.
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $InputObject,

        # Leave "@odata.context" and "<property>@odata.context" out of the top level.
        [Parameter()]
        [switch] $RemoveAnnotation
    )

    $value = $InputObject
    if ($null -eq $value) { return $null }
    if ($value -is [string] -or $value -is [bool]) { return $value }
    if ($value -is [char] -or $value -is [guid] -or $value -is [System.Enum]) { return [string]$value }
    if ($value -is [datetime]) {
        $date = [datetime]$value
        if ($date.Kind -eq [System.DateTimeKind]::Unspecified) {
            return $date.ToString('yyyy-MM-ddTHH:mm:ss.FFFFFFF', [cultureinfo]::InvariantCulture)
        }
        return $date.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.FFFFFFF', [cultureinfo]::InvariantCulture) + 'Z'
    }
    if ($value -is [System.DateTimeOffset]) {
        return ([System.DateTimeOffset]$value).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ss.FFFFFFF', [cultureinfo]::InvariantCulture) + 'Z'
    }
    if ($value -is [System.ValueType]) { return $value }

    if ($value -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($name in @($value.Keys)) {
            if ($RemoveAnnotation -and ([string]$name).EndsWith('@odata.context', [System.StringComparison]::Ordinal)) { continue }
            $copy[[string]$name] = ConvertTo-MtBackupValue -InputObject $value[$name]
        }
        return $copy
    }
    if ($value -is [System.Management.Automation.PSCustomObject]) {
        $copy = [ordered]@{}
        foreach ($property in $value.PSObject.Properties) {
            if ($property.MemberType -notin 'NoteProperty', 'Property') { continue }
            if ($RemoveAnnotation -and $property.Name.EndsWith('@odata.context', [System.StringComparison]::Ordinal)) { continue }
            $copy[$property.Name] = ConvertTo-MtBackupValue -InputObject $property.Value
        }
        return $copy
    }
    if ($value -is [System.Collections.IEnumerable]) {
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $value) { $items.Add((ConvertTo-MtBackupValue -InputObject $item)) }
        return , $items.ToArray()
    }
    return [string]$value
}
