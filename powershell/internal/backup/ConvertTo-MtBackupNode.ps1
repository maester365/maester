function ConvertTo-MtBackupNode {
    <#
    .SYNOPSIS
    Internal: Parses the JSON text of one Graph object (Invoke-MtGraphRequest -OutputType Json) into a JSON node for the backup.

    .DESCRIPTION
    Backup-MtTenant reads each object as the text Graph sent and adds its children to it. It works on
    System.Text.Json nodes, not PowerShell objects, so nothing is reinterpreted: a date keeps its exact text
    ("2026-01-01T00:00:00.1200000Z" stays as it is), a string that looks like a date stays a string, and a number
    keeps the digits Graph wrote. Each call parses the text again, so a node never belongs to the session cache.

    With -RemoveAnnotation, a top-level "@odata.context" and the "<property>@odata.context" Graph adds beside a
    navigation property read with $expand (federatedIdentityCredentials@odata.context) are left out: they name the
    request, not the object. Other annotations, such as "@odata.type", are kept because a restore needs them.

    .EXAMPLE
    ConvertTo-MtBackupNode -Json '{"@odata.context":"x","id":"1"}' -RemoveAnnotation

    Returns a JsonObject with only the id.
    #>
    [CmdletBinding()]
    [OutputType([System.Text.Json.Nodes.JsonNode])]
    param(
        # The JSON text of the object.
        [Parameter(Mandatory)]
        [string] $Json,

        # Leave "@odata.context" and "<property>@odata.context" out of the top level.
        [Parameter()]
        [switch] $RemoveAnnotation
    )

    $node = [System.Text.Json.Nodes.JsonNode]::Parse($Json)
    if ($RemoveAnnotation -and $node -is [System.Text.Json.Nodes.JsonObject]) {
        $names = @(foreach ($property in $node) { $property.Key })
        foreach ($name in $names) {
            if ($name.EndsWith('@odata.context', [System.StringComparison]::Ordinal)) { $null = $node.Remove($name) }
        }
    }
    # A JSON object is enumerable: -NoEnumerate keeps PowerShell from unrolling it into its properties.
    Write-Output -InputObject $node -NoEnumerate
}
