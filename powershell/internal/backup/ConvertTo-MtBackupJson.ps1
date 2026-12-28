function ConvertTo-MtBackupJson {
    <#
    .SYNOPSIS
    Internal: Writes a backup object (a JSON node from ConvertTo-MtBackupNode) as compact JSON text for the engine.

    .DESCRIPTION
    The engine canonicalizes what it is given (sorted keys, indentation, final newline), so this only has to be
    complete and stable. The node is written as it is, so every value keeps the text Graph sent. Only JSON's own
    characters are escaped (relaxed escaping): the text goes to the engine, never into HTML, so "+" or "é" in a value
    stays readable instead of becoming \u002B or \u00E9.

    .EXAMPLE
    ConvertTo-MtBackupJson -InputObject ([System.Text.Json.Nodes.JsonNode]::Parse('{"id":"x"}'))

    Returns {"id":"x"}.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The object to write. $null writes null.
        [Parameter(Mandatory)]
        [AllowNull()]
        [System.Text.Json.Nodes.JsonNode] $InputObject
    )

    if ($null -eq $InputObject) { return 'null' }
    $options = [System.Text.Json.JsonSerializerOptions]::new()
    $options.Encoder = [System.Text.Encodings.Web.JavaScriptEncoder]::UnsafeRelaxedJsonEscaping
    return $InputObject.ToJsonString($options)
}
