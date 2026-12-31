function Get-MtRestoreEvalInventory {
    <#
    .SYNOPSIS
    Internal: Lists the objects of a restore recipe's type in the tenant: the ones a restore eval created, and a content
    hash of every other one.

    .DESCRIPTION
    Invoke-MtRestoreEval removes the test objects an earlier run left behind (those whose display name starts with
    MaesterRestoreEval-), and proves at the end that it changed nothing else (eval L5) by comparing the hashes of the
    other objects before and after. Each object is hashed the way a restore compares it: the catalogue's $select, and
    without read-only and volatile properties. Reads go to Graph, not the session cache.

    .EXAMPLE
    Get-MtRestoreEvalInventory -Entry $entry -Recipe $recipe

    Returns @{ Eval = test objects; Others = @{ id = hash } }.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The catalogue entry of the type.
        [Parameter(Mandatory)]
        [object] $Entry,

        # The type's restore recipe (MtRestoreRecipe).
        [Parameter(Mandatory)]
        [object] $Recipe
    )

    $source = $Entry.source
    if ($Recipe.IsCmdlet) {
        # Exchange Online and Security & Compliance: one Get- cmdlet lists every object, read now, not from the cache.
        $evalObjects = [System.Collections.Generic.List[object]]::new()
        $others = @{}
        $prefix = [Maester.Engine.Backup.Restore.MtRestoreEval]::Prefix
        $nameProperty = if ($Recipe.Eval -and $Recipe.Eval.NameProperty) { [string]$Recipe.Eval.NameProperty } else { [string]$Entry.name }
        $parameters = [ordered]@{}
        if ($source.parameters) { foreach ($p in $source.parameters.PSObject.Properties) { $parameters[$p.Name] = $p.Value } }
        $answer = Invoke-MtRestoreCommand -Endpoint ([string]$source.endpoint) -Command ([string]$source.command) -Parameters ($parameters | ConvertTo-Json -Depth 20 -Compress)
        if ($answer.Status -ge 300) { throw "Could not list $($Entry.type): $([Maester.Engine.Backup.Restore.MtRestoreRunner]::ErrorMessage($answer.Body))" }
        $list = [System.Text.Json.Nodes.JsonNode]::Parse([string]$answer.Body)['value']
        for ($i = 0; $i -lt $list.Count; $i++) {
            $row = ConvertTo-MtBackupServiceRow -Json $list[$i].ToJsonString()
            # Removed, waiting to be purged (Security & Compliance): gone for the eval.
            if ([string]$row['Mode'] -eq 'PendingDeletion') { continue }
            $id = [string]$row[[string]$Entry.key]
            # A Teams policy is named Tag:<name>.
            $name = if ($row[$nameProperty]) { ([string]$row[$nameProperty]) -replace '^Tag:', '' } else { '' }
            if ($name.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                $evalObjects.Add([pscustomobject]@{ Id = $id; DisplayName = $name })
            } else {
                $others[$id] = [Maester.Engine.Backup.Restore.MtRestoreCompare]::Hash($row.ToJsonString(), $Recipe, [string[]]@($Entry.volatile))
            }
        }
        return @{ Eval = @($evalObjects); Others = $others }
    }
    $select = if ($source.select) { '$select=' + (@($source.select) -join ',') } else { $null }
    $next = "$($source.apiVersion)/$(([string]$source.path).TrimStart('/'))" + $(if ($select) { "?$select" } else { '' })
    $evalObjects = [System.Collections.Generic.List[object]]::new()
    $others = @{}
    $prefix = [Maester.Engine.Backup.Restore.MtRestoreEval]::Prefix
    $nameProperty = if ($Recipe.Eval -and $Recipe.Eval.NameProperty) { [string]$Recipe.Eval.NameProperty } else { 'displayName' }
    while ($next) {
        $json = Invoke-MtGraphTransport -Method GET -Uri $next -OutputType Json
        $page = [System.Text.Json.Nodes.JsonNode]::Parse([string]$json)
        foreach ($item in @($page['value'])) {
            if ($null -eq $item) { continue }
            $id = [string]$item['id']
            $name = if ($item[$nameProperty]) { [string]$item[$nameProperty] } else { '' }
            if ($name.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                $evalObjects.Add([pscustomobject]@{ Id = $id; DisplayName = $name })
            } else {
                $others[$id] = [Maester.Engine.Backup.Restore.MtRestoreCompare]::Hash($item.ToJsonString(), $Recipe, [string[]]@($Entry.volatile))
            }
        }
        $link = $page['@odata.nextLink']
        $next = if ($link) { [string]$link } else { $null }
    }
    return @{ Eval = @($evalObjects); Others = $others }
}
