function Read-MtBackupRestType {
    <#
    .SYNOPSIS
    Internal: Reads every object of one REST catalogue entry (Azure Resource Manager, Microsoft Fabric or the Power
    Platform admin API), with its children, for Backup-MtTenant.

    .DESCRIPTION
    Sends the entry's request with Invoke-MtBackupRestRequest and follows every page (nextLink, or continuationUri for
    Fabric). The objects are the rows of the answer's source.list property (value when the entry names none), or the
    whole answer for a singleton. Each object is stored as the JSON the service sent, without "@odata.context".

    Placeholders in a path: {tenantId} is the tenant being backed up; {scope} is each Azure scope source.scope names
    (management groups, subscriptions or both, Get-MtBackupAzureScope), so the entry is read once per scope and an object
    seen at two scopes (a custom role assignable at both) is kept once. A child's {id} is the object's key.

    The key and the name may be a dotted path into the object (properties.displayName). A failed read is a gap, with the
    status Get-MtBackupGraphError gives it (a 401 or 403 is forbidden), unless source.ignoreErrors lists it: then nothing is
    configured there. For a scoped entry a failed scope is a gap for that scope and the type is partial, or, when every
    scope failed for the same reason, the type gets that status and one gap. A failed child read is a gap for its parent,
    the object is kept without that child, and the type is partial. Writes nothing: Backup-MtTenant writes the objects.

    Returns the same shape as Read-MtBackupType: Type, Status, Objects (Key, Name, Value: a System.Text.Json node), Gaps,
    Refs (none), Delta ($null) and KeepLink.

    .EXAMPLE
    Read-MtBackupRestType -Entry (Get-MtBackupCatalogue -Type 'fabric/tenant-settings') -TenantId $tenantId -ScopeCache @{}

    Returns the Microsoft Fabric tenant settings of the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The catalogue entry, from Get-MtBackupCatalogue. Its source kind must be rest.
        [Parameter(Mandatory)]
        [object] $Entry,

        # The tenant being backed up, for {tenantId} in a path.
        [Parameter(Mandatory)]
        [string] $TenantId,

        # A hashtable kept for the run: the Azure scopes, listed once (Get-MtBackupAzureScope).
        [Parameter(Mandatory)]
        [hashtable] $ScopeCache
    )

    $type = [string]$Entry.type
    $source = $Entry.source
    $endpoint = [string]$source.endpoint
    $gaps = [System.Collections.Generic.List[object]]::new()
    $objects = [System.Collections.Generic.List[object]]::new()
    $result = [pscustomobject]@{
        Type = $type; Status = 'complete'; Objects = $objects; Gaps = $gaps
        Refs = [System.Collections.Generic.List[object]]::new(); Delta = $null; KeepLink = $true
    }
    $method = if ($source.method) { [string]$source.method } else { 'GET' }
    $listProperty = if ($source.list) { [string]$source.list } else { 'value' }
    $ignoreErrors = [string[]]@($source.ignoreErrors | Where-Object { $_ })

    # The query string of a path: the entry's query, its values escaped.
    $toQuery = {
        param($Query)
        if (-not $Query) { return '' }
        $pairs = foreach ($property in $Query.PSObject.Properties) { '{0}={1}' -f $property.Name, [uri]::EscapeDataString([string]$property.Value) }
        if ($pairs) { '?' + ($pairs -join '&') } else { '' }
    }
    # The text of a property of an object, which may be a dotted path (properties.displayName).
    $textOf = {
        param($Node, [string] $Name)
        if (-not $Name) { return $null }
        $current = $Node
        $parts = $Name.Split('.')
        for ($i = 0; $i -lt $parts.Count - 1; $i++) {
            $next = $null
            if ($current -isnot [System.Text.Json.Nodes.JsonObject] -or -not $current.TryGetPropertyValue($parts[$i], [ref] $next)) { return $null }
            $current = $next
        }
        Get-MtBackupNodeText -Node $current -Name $parts[-1]
    }
    # Every row of a paged read: the rows of each page's list property, or the answer itself for a single object.
    $readAll = {
        param([string] $Path, [string] $List, [bool] $Single, [string] $RequestMethod)
        $rows = [System.Collections.Generic.List[System.Text.Json.Nodes.JsonNode]]::new()
        $next = $Path
        while ($next) {
            $text = Invoke-MtBackupRestRequest -Endpoint $endpoint -Path $next -Method $RequestMethod
            $next = $null
            if ([string]::IsNullOrWhiteSpace($text)) { break }
            $document = [System.Text.Json.Nodes.JsonNode]::Parse($text)
            if ($Single) { $rows.Add($document); break }
            $items = $null
            if ($document -is [System.Text.Json.Nodes.JsonArray]) { $items = $document }
            elseif ($document -is [System.Text.Json.Nodes.JsonObject]) {
                if (-not $document.TryGetPropertyValue($List, [ref] $items) -or $items -isnot [System.Text.Json.Nodes.JsonArray]) {
                    throw "The answer to $Path has no '$List' list."
                }
                foreach ($link in 'nextLink', 'continuationUri', '@odata.nextLink') {
                    $linkNode = $null
                    if ($document.TryGetPropertyValue($link, [ref] $linkNode) -and $null -ne $linkNode) { $next = [string]$linkNode.GetValue[string](); break }
                }
            }
            if ($items -is [System.Text.Json.Nodes.JsonArray]) {
                for ($i = 0; $i -lt $items.Count; $i++) { if ($null -ne $items[$i]) { $rows.Add($items[$i]) } }
            }
            # A POST lists in one answer; a next page is read with GET.
            $RequestMethod = 'GET'
        }
        , $rows
    }
    $addGap = {
        param([string] $Key, $ErrorRecord, [string] $What)
        $info = Get-MtBackupGraphError -ErrorRecord $ErrorRecord
        $detail = if ($What) { "${What}: $($info.Detail)" } else { $info.Detail }
        $gaps.Add([ordered]@{ type = $type; key = $(if ($Key) { $Key } else { $null }); reason = $info.Reason; detail = $detail })
        $info
    }

    # The connection must be for the tenant being backed up: Connect-Maester keeps an Az context it finds, which can be
    # another tenant's than the Graph connection's.
    $connectionTenant = [string](Get-MtBackupRestConnection -Endpoint $endpoint).TenantId
    if ($connectionTenant -and $connectionTenant -ne $TenantId) {
        $result.Status = 'failed'
        $gaps.Add([ordered]@{ type = $type; key = $null; reason = 'failed'; detail = "The $endpoint connection is for tenant $connectionTenant, not $TenantId, the tenant being backed up. Connect with Connect-Maester -Service Azure -TenantId $TenantId." })
        return $result
    }

    $path = ([string]$source.path).Replace('{tenantId}', $TenantId)
    $query = & $toQuery $source.query
    # The requests of the entry: one, or one per Azure scope.
    $requests = [System.Collections.Generic.List[object]]::new()
    if ($path.Contains('{scope}')) {
        $kinds = [string[]]@($source.scope | Where-Object { $_ })
        if (-not $kinds) { $kinds = @('subscription') }
        $scopes = @(Get-MtBackupAzureScope -Kind $kinds -Cache $ScopeCache)
        foreach ($scopeKind in $kinds) {
            $listError = $ScopeCache["$($scopeKind)Error"]
            if (-not $listError) { continue }
            # A connection that cannot list the management groups (most can't without Reader at the root) still reads
            # the subscriptions it sees, so that alone is no gap. Any other list that failed is one.
            if ($scopeKind -eq 'managementGroup' -and $kinds -contains 'subscription' -and -not $ScopeCache['subscriptionError']) {
                Write-Verbose "Backup: $type is not read at management groups: they could not be listed."
                continue
            }
            $null = & $addGap $null $listError "The Azure $($scopeKind)s could not be listed"
        }
        foreach ($scope in $scopes) { $requests.Add([pscustomobject]@{ Scope = $scope.Path; Path = $path.Replace('{scope}', $scope.Path) + $query }) }
        if ($gaps.Count -gt 0) {
            # Nothing listed: the type gets the list's status. Otherwise the scopes that were listed are read, and the type
            # is partial.
            if ($requests.Count -eq 0) { $result.Status = $gaps[0].reason; return $result }
            $result.Status = 'partial'
        }
    } else {
        $requests.Add([pscustomobject]@{ Scope = $null; Path = $path + $query })
    }

    Update-MtBackupView -Phase list
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $failedScopes = [System.Collections.Generic.List[object]]::new()
    foreach ($request in $requests) {
        try {
            $rows = & $readAll $request.Path $listProperty ([bool]$source.singleton) $method
        } catch {
            $info = Get-MtBackupGraphError -ErrorRecord $_
            if ($ignoreErrors.Count -gt 0 -and (Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError $ignoreErrors)) {
                Write-Verbose "Backup: $type is not configured$(if ($request.Scope) { " at $($request.Scope)" }) ($($info.Detail))."
                continue
            }
            $failedScopes.Add([pscustomobject]@{ Scope = $request.Scope; Info = $info })
            continue
        }
        foreach ($row in $rows) {
            if ($row -isnot [System.Text.Json.Nodes.JsonObject]) { continue }
            $value = ConvertTo-MtBackupNode -Json $row.ToJsonString() -RemoveAnnotation
            $key = ''
            if (-not $source.singleton) {
                $key = & $textOf $value ([string]$Entry.key)
                if ([string]::IsNullOrEmpty($key)) {
                    $result.Status = 'partial'
                    $gaps.Add([ordered]@{ type = $type; key = $null; reason = 'failed'; detail = "An object has no value for its key property '$($Entry.key)'. It was not stored." })
                    continue
                }
            }
            if (-not $seen.Add($key)) { continue }
            $name = & $textOf $value ([string]$Entry.name)
            if ([string]::IsNullOrEmpty($name)) { $name = if ($source.singleton) { [string]$Entry.displayName } else { $key } }
            $objects.Add([pscustomobject]@{ Key = $key; Name = $name; Value = $value })
        }
    }
    if ($failedScopes.Count -gt 0) {
        $reasons = @($failedScopes | ForEach-Object { $_.Info.Reason } | Sort-Object -Unique)
        if ($failedScopes.Count -eq $requests.Count -and $reasons.Count -eq 1) {
            # Every scope (or the one request) failed the same way: one gap, the type's status.
            $result.Status = $reasons[0]
            $detail = $failedScopes[0].Info.Detail
            if ($requests.Count -gt 1) { $detail = "Every scope ($($requests.Count)) failed. $detail" }
            $gaps.Add([ordered]@{ type = $type; key = $null; reason = $reasons[0]; detail = $detail })
            return $result
        }
        $result.Status = 'partial'
        foreach ($failed in $failedScopes) {
            $gaps.Add([ordered]@{ type = $type; key = $failed.Scope; reason = $failed.Info.Reason; detail = $failed.Info.Detail })
        }
    }

    # Children: one read per object and child, stored on the object under the child's property.
    $children = @($Entry.children | Where-Object { $_ })
    if ($children.Count -gt 0 -and $objects.Count -gt 0) {
        Update-MtBackupView -Phase children
        foreach ($object in $objects) {
            foreach ($child in $children) {
                $childPath = ([string]$child.path).Replace('{tenantId}', $TenantId).Replace('{id}', [string]$object.Key) + (& $toQuery $child.query)
                try {
                    $rows = & $readAll $childPath 'value' ([bool]$child.single) 'GET'
                    if ($child.single) {
                        $node = if ($rows.Count) { ConvertTo-MtBackupNode -Json $rows[0].ToJsonString() -RemoveAnnotation } else { $null }
                    } else {
                        $node = [System.Text.Json.Nodes.JsonArray]::new()
                        foreach ($row in $rows) { $node.Add((ConvertTo-MtBackupNode -Json $row.ToJsonString() -RemoveAnnotation)) }
                    }
                    $object.Value[[string]$child.property] = $node
                } catch {
                    $info = Get-MtBackupGraphError -ErrorRecord $_
                    $childIgnore = [string[]]@($child.ignoreErrors | Where-Object { $_ })
                    if ($childIgnore.Count -gt 0 -and (Test-MtBackupIgnoredError -ErrorInfo $info -IgnoreError $childIgnore)) { continue }
                    if ($result.Status -eq 'complete') { $result.Status = 'partial' }
                    $gaps.Add([ordered]@{ type = $type; key = [string]$object.Key; reason = $info.Reason; detail = "$($child.property): $($info.Detail)" })
                }
            }
        }
    }
    return $result
}
