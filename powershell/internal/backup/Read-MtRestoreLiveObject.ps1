function Read-MtRestoreLiveObject {
    <#
    .SYNOPSIS
    Internal: Reads one object from the tenant the way the backup stores it, for a restore to compare with, without any
    cache.

    .DESCRIPTION
    Reads the object with the catalogue entry's path, $select and API version, and adds the entry's children (such as a
    group's members and owners) as sorted arrays of ids, as Backup-MtTenant stores them. A restore must see the tenant
    as it is now, after its own writes, so the read goes through Invoke-MtGraphTransport and not the session cache.
    Returns the object's JSON text, or nothing when it does not exist.

    .EXAMPLE
    Read-MtRestoreLiveObject -Entry (Get-MtBackupCatalogue -Type 'entra/group') -Key 'fa4efa4e-0000-4000-8000-00000000d001'

    Returns the group with its members and owners, or nothing when it does not exist.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The catalogue entry of the object's type.
        [Parameter(Mandatory)]
        [object] $Entry,

        # The object's key; empty for a singleton.
        [Parameter()]
        [AllowEmptyString()]
        [string] $Key
    )

    $source = $Entry.source
    $query = @()
    if ($source.select) { $query += '$select=' + (@($source.select) -join ',') }
    $path = if ($source.singleton) { [string]$source.path } else { "$($source.path)/$([uri]::EscapeDataString($Key))" }
    $uri = "$($source.apiVersion)/$($path.TrimStart('/'))" + $(if ($query) { '?' + ($query -join '&') } else { '' })
    try {
        $json = Invoke-MtGraphTransport -Method GET -Uri $uri -OutputType Json
    } catch {
        $info = Get-MtBackupGraphError -ErrorRecord $_
        if ($info.Status -eq 404) { return }
        throw "Could not read $($Entry.type) $Key from the tenant: $($info.Detail)"
    }
    if ([string]::IsNullOrWhiteSpace($json)) { return }
    $node = [System.Text.Json.Nodes.JsonNode]::Parse([string]$json)
    if ($source.singleton -and $node -is [System.Text.Json.Nodes.JsonObject] -and $node.ContainsKey('value')) {
        # A singleton some API versions return as a collection of one.
        $items = $node['value']
        if ($items.Count -eq 0) { return }
        $node = [System.Text.Json.Nodes.JsonNode]::Parse($items[0].ToJsonString())
    }
    foreach ($name in @($node.AsObject() | ForEach-Object Key)) {
        if ($name.EndsWith('@odata.context', [System.StringComparison]::Ordinal)) { $null = $node.AsObject().Remove($name) }
    }

    foreach ($child in @($Entry.children | Where-Object { $_ -and $_.ids })) {
        $childPath = ([string]$child.path).Replace('{id}', [uri]::EscapeDataString($Key))
        $next = "$($child.apiVersion)/$($childPath.TrimStart('/'))?`$select=id"
        if ($child.top) { $next += "&`$top=$($child.top)" }
        $ids = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::Ordinal)
        while ($next) {
            try {
                $page = Invoke-MtGraphTransport -Method GET -Uri $next -OutputType Json | ConvertFrom-Json
            } catch {
                $info = Get-MtBackupGraphError -ErrorRecord $_
                # Just after an undelete or a create, Graph can return the object before its relationships: not there yet.
                if ($info.Status -eq 404) { return }
                throw "Could not read the $($child.property) of $($Entry.type) $Key from the tenant: $($info.Detail)"
            }
            foreach ($item in @($page.value)) { if ($item.id) { $null = $ids.Add([string]$item.id) } }
            $next = $page.'@odata.nextLink'
        }
        $array = [System.Text.Json.Nodes.JsonArray]::new()
        foreach ($id in $ids) { $array.Add([System.Text.Json.Nodes.JsonValue]::Create($id)) }
        $node[[string]$child.property] = $array
    }
    return $node.ToJsonString()
}
