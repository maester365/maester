function ConvertTo-MtBackupAuditJson {
    <#
    .SYNOPSIS
    Internal: The JSON text of an object an audit event holds, compacted to one line, or $null when it holds none.

    .DESCRIPTION
    Entra gives the whole object of some changes (a Conditional Access policy before and after) as JSON text. It is
    kept as text, parsed with System.Text.Json only to check it and take out its spaces, so its values are written
    exactly as the audit log gave them (ConvertFrom-Json would turn dates into local times). Empty text, and text
    that is not a JSON object, return $null.

    .EXAMPLE
    ConvertTo-MtBackupAuditJson -Value '{ "id": "x", "state": "enabled" }'

    Returns {"id":"x","state":"enabled"}.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The text of the modified property.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    try {
        $node = [System.Text.Json.Nodes.JsonNode]::Parse($Value)
    } catch {
        return $null
    }
    if ($node -isnot [System.Text.Json.Nodes.JsonObject]) { return $null }
    return $node.ToJsonString()
}
