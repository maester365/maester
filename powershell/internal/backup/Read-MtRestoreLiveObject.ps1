function Read-MtRestoreLiveObject {
    <#
    .SYNOPSIS
    Internal: Reads one object from the tenant the way the backup stores it, for a restore to compare with, without any
    cache.

    .DESCRIPTION
    Reads the object with the catalogue entry's path, $select, $expand and API version, and adds the entry's children as
    Backup-MtTenant stores them: a group's members and owners as sorted arrays of ids, an Intune policy's assignments
    or settings as arrays of objects (a single child as one object). A restore must see the tenant
    as it is now, after its own writes, so the read goes through Invoke-MtGraphTransport and not the session cache.
    An Exchange Online or Security & Compliance type is read with its Get- cmdlet and -Identity through
    Invoke-MtRestoreCommand, also uncached, and converted as the backup converts its rows.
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
    if ($source.kind -eq 'cmdlet' -and $source.endpoint -in 'exchange', 'compliance', 'teams', 'sharepoint') {
        # Exchange Online and Security & Compliance: the Get- cmdlet with -Identity, read now, not from the cache.
        $parameters = [ordered]@{}
        if ($source.parameters) { foreach ($p in $source.parameters.PSObject.Properties) { $parameters[$p.Name] = $p.Value } }
        if (-not $source.singleton) { $parameters['Identity'] = $Key }
        $answer = Invoke-MtRestoreCommand -Endpoint ([string]$source.endpoint) -Command ([string]$source.command) -Parameters ($parameters | ConvertTo-Json -Depth 20 -Compress)
        if ($answer.Status -eq 404) { return }
        if ($answer.Status -ge 300) { throw "Could not read $($Entry.type) $Key from the tenant: $([Maester.Engine.Backup.Restore.MtRestoreRunner]::ErrorMessage($answer.Body))" }
        $list = [System.Text.Json.Nodes.JsonNode]::Parse([string]$answer.Body)['value']
        if ($null -eq $list -or $list.Count -eq 0) { return }
        $row = ConvertTo-MtBackupServiceRow -Json $list[0].ToJsonString()
        # Security & Compliance keeps a removed label or policy listed, Mode PendingDeletion, until it is purged.
        if ([string]$row['Mode'] -eq 'PendingDeletion') { return }
        return $row.ToJsonString()
    }
    $query = @()
    if ($source.select) { $query += '$select=' + (@($source.select) -join ',') }
    if ($source.expand) { $query += '$expand=' + (@($source.expand) -join ',') }
    $path = if ($source.singleton) { [string]$source.path } else { "$($source.path)/$([uri]::EscapeDataString($Key))" }
    $uri = "$($source.apiVersion)/$($path.TrimStart('/'))" + $(if ($query) { '?' + ($query -join '&') } else { '' })
    try {
        $json = Invoke-MtGraphTransport -Method GET -Uri $uri -OutputType Json
    } catch {
        $info = Get-MtBackupGraphError -ErrorRecord $_
        if ($info.NotFound) { return }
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

    foreach ($child in @($Entry.children | Where-Object { $_ -and -not $_.ids })) {
        $childPath = ([string]$child.path).Replace('{id}', [uri]::EscapeDataString($Key))
        $childVersion = if ($child.apiVersion) { [string]$child.apiVersion } else { [string]$source.apiVersion }
        $childQuery = @()
        if ($child.select) { $childQuery += '$select=' + (@($child.select) -join ',') }
        if ($child.expand) { $childQuery += '$expand=' + (@($child.expand) -join ',') }
        if ($child.top) { $childQuery += '$top=' + $child.top }
        $next = "$childVersion/$($childPath.TrimStart('/'))" + $(if ($childQuery) { '?' + ($childQuery -join '&') } else { '' })
        $array = [System.Text.Json.Nodes.JsonArray]::new()
        $single = $null
        $ignored = $false
        while ($next) {
            try {
                $text = Invoke-MtGraphTransport -Method GET -Uri $next -OutputType Json
            } catch {
                $info = Get-MtBackupGraphError -ErrorRecord $_
                if (Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError @($child.ignoreErrors)) { $ignored = $true; break }
                if ($info.NotFound) { return }
                throw "Could not read the $($child.property) of $($Entry.type) $Key from the tenant: $($info.Detail)"
            }
            if ([string]::IsNullOrWhiteSpace($text)) { break }
            $page = [System.Text.Json.Nodes.JsonNode]::Parse([string]$text)
            $next = $null
            if ($page -is [System.Text.Json.Nodes.JsonObject] -and $page.ContainsKey('value') -and $page['value'] -is [System.Text.Json.Nodes.JsonArray]) {
                foreach ($item in @($page['value'])) {
                    $array.Add((ConvertTo-MtBackupNode -Json $item.ToJsonString() -RemoveAnnotation))
                }
                if ($page.ContainsKey('@odata.nextLink')) { $next = [string]$page['@odata.nextLink'].GetValue[string]() }
            } else {
                $single = ConvertTo-MtBackupNode -Json $page.ToJsonString() -RemoveAnnotation
            }
        }
        if ($child.single) {
            if ($null -eq $single -and $array.Count -gt 0) { $single = ConvertTo-MtBackupNode -Json $array[0].ToJsonString() }
            if ($null -ne $single) { $node[[string]$child.property] = $single }
        } elseif (-not $ignored -or $array.Count -eq 0) {
            $node[[string]$child.property] = $array
        }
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
                if ($info.NotFound) { return }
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
