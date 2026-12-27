function Get-MtPkiProperty {
    [OutputType([object], [object[]])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object] $InputObject,
        [Parameter(Mandatory)] [string] $Name,
        [switch] $AllowNull
    )

    $value = $InputObject
    foreach ($segment in $Name.Split('.')) {
        if ($null -eq $value) { throw "Missing PKI evidence property '$Name'." }
        if ($value -is [System.Collections.IDictionary]) {
            if (-not $value.Contains($segment)) { throw "Missing PKI evidence property '$Name'." }
            $value = $value[$segment]
        } else {
            $property = $value.PSObject.Properties[$segment]
            if ($null -eq $property) { throw "Missing PKI evidence property '$Name'." }
            $value = $property.Value
        }
    }
    if ($null -eq $value -and -not $AllowNull) { throw "Null PKI evidence property '$Name'." }
    # A certificate is one binary value; other collections follow normal pipeline semantics.
    if ($value -is [byte[]]) { return ,$value }
    return $value
}
