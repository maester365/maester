function ConvertTo-MtBackupAuditLine {
    <#
    .SYNOPSIS
    Internal: One audit change as the line of JSON the audit history keeps.

    .DESCRIPTION
    The change is written as compact JSON. before and after, when the change has them, are JSON text already (from
    ConvertTo-MtBackupAuditJson), so they are written as that JSON, not as strings.

    .EXAMPLE
    ConvertTo-MtBackupAuditLine -Change $change

    Returns {"id":"entra:...","source":"entra",...,"before":{...},"after":{...}}.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The change, from ConvertFrom-MtEntraAuditEvent or ConvertFrom-MtIntuneAuditEvent.
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $Change
    )

    $rest = [ordered]@{}
    foreach ($name in $Change.Keys) {
        if ($name -notin 'before', 'after') { $rest[$name] = $Change[$name] }
    }
    $line = ConvertTo-Json -InputObject $rest -Depth 100 -Compress
    if (-not ($Change.Contains('before') -or $Change.Contains('after'))) { return $line }
    $builder = [System.Text.StringBuilder]::new($line.Substring(0, $line.Length - 1))
    foreach ($name in 'before', 'after') {
        if (-not $Change.Contains($name)) { continue }
        $value = $Change[$name]
        $json = if ($null -eq $value) { 'null' } else { [System.Text.Json.Nodes.JsonNode]::Parse([string]$value).ToJsonString() }
        $null = $builder.Append(',"').Append($name).Append('":').Append($json)
    }
    return $builder.Append('}').ToString()
}
