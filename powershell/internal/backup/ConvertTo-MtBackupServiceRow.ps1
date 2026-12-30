function ConvertTo-MtBackupServiceRow {
    <#
    .SYNOPSIS
    Internal: Turns one row an Exchange Online, Security & Compliance or Teams cmdlet returned over REST into the
    object a backup stores.

    .DESCRIPTION
    The backup and the restore's read-back both use it, so an object read back after a restore compares with the
    backed-up one: annotations (Prop@odata.type, Prop@data.type, @odata.*) are dropped and the services' hashtables
    ([{_key,_value}]) become objects.

    .EXAMPLE
    ConvertTo-MtBackupServiceRow -Json '{"Identity":"Default","Name":"Default","BulkThreshold@data.type":"Int32","BulkThreshold":7}'

    Returns the row without its annotation, as a JsonObject.
    #>
    [CmdletBinding()]
    [OutputType([System.Text.Json.Nodes.JsonObject])]
    param(
        # The row as JSON.
        [Parameter(Mandatory)]
        [string] $Json
    )

    $value = ConvertTo-MtBackupNode -Json $Json
    $names = @(foreach ($property in $value) { $property.Key })
    foreach ($name in $names) {
        if ($name.EndsWith('@data.type', [System.StringComparison]::Ordinal) -or $name.EndsWith('@odata.type', [System.StringComparison]::Ordinal) -or
            $name.StartsWith('@', [System.StringComparison]::Ordinal)) {
            $null = $value.Remove($name)
        }
    }
    $row = ConvertFrom-MtBackupServiceHashtable -Node $value
    Write-Output -InputObject $row -NoEnumerate
}
