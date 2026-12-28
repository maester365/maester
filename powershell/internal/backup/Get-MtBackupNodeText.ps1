function Get-MtBackupNodeText {
    <#
    .SYNOPSIS
    Internal: The text of a top-level property of a backup object: a string as it is, anything else as JSON.

    .DESCRIPTION
    Used for an object's key and name. Returns $null when the node is not a JSON object, the name is empty, or the
    property is absent or null.

    .EXAMPLE
    Get-MtBackupNodeText -Node ([System.Text.Json.Nodes.JsonNode]::Parse('{"Identity":"Global"}')) -Name Identity

    Returns Global.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The object.
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $Node,

        # The property name.
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Name
    )

    if (-not $Name -or $Node -isnot [System.Text.Json.Nodes.JsonObject]) { return $null }
    $propertyNode = $null
    if (-not $Node.TryGetPropertyValue($Name, [ref] $propertyNode) -or $null -eq $propertyNode) { return $null }
    if ($propertyNode.GetValueKind() -eq [System.Text.Json.JsonValueKind]::String) { return $propertyNode.GetValue[string]() }
    return $propertyNode.ToJsonString()
}
