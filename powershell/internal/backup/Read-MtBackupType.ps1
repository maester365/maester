function Read-MtBackupType {
    <#
    .SYNOPSIS
    Internal: Reads every object of one Graph catalogue entry, with its children, for Backup-MtTenant.

    .DESCRIPTION
    Reads the entry's list (or its one object, for a singleton) through Invoke-MtGraphRequest -OutputType Json, so
    each object is the JSON text Graph sent, then each child for all parents at once (Read-MtBackupGraphChild). An entry with the header ConsistencyLevel: eventual is an advanced
    query, so the list read also sends $count=true. Writes nothing: Backup-MtTenant writes the objects it returns.

    Returns Type, Status (complete, partial, failed, notLicensed or forbidden), Objects (Key, Name, Value: a
    System.Text.Json node of the object with the children merged under their property, see ConvertTo-MtBackupNode)
    and Gaps (type, key, reason, detail).

    A failed list read is a gap for the type, with the status Get-MtBackupGraphError gives it. A failed child read is
    a gap for its parent, the object is kept without that child, and the type is partial.

    .EXAMPLE
    Read-MtBackupType -Entry (Get-MtBackupCatalogue -Type 'entra/named-location')

    Returns the named locations of the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The catalogue entry, from Get-MtBackupCatalogue. Its source kind must be graph.
        [Parameter(Mandatory)]
        [object] $Entry
    )

    $type = [string]$Entry.type
    $source = $Entry.source
    $apiVersion = if ($source.apiVersion) { [string]$source.apiVersion } else { 'v1.0' }
    $gaps = [System.Collections.Generic.List[object]]::new()
    $objects = [System.Collections.Generic.List[object]]::new()
    $result = [pscustomobject]@{ Type = $type; Status = 'complete'; Objects = $objects; Gaps = $gaps }

    $request = @{ RelativeUri = ([string]$source.path).TrimStart('/'); ApiVersion = $apiVersion; OutputType = 'Json' }
    if ($source.select) { $request.Select = [string[]]@($source.select) }
    if ($source.filter) { $request.Filter = [string]$source.filter }
    $query = @{}
    if ($source.expand) { $query['$expand'] = (@($source.expand) -join ',') }
    if ($source.headers) {
        foreach ($header in $source.headers.PSObject.Properties) {
            if ($header.Name -eq 'ConsistencyLevel') {
                $request.ConsistencyLevel = [string]$header.Value
                # An entry asks for ConsistencyLevel: eventual for an advanced query on directory objects (such as
                # federatedIdentityCredentials/$count ne 0), which Graph answers only with $count=true as well.
                if ([string]$header.Value -eq 'eventual') { $query['$count'] = 'true' }
            } elseif ($header.Name -eq 'Prefer' -and [string]$header.Value -match 'include-unknown-enum-members') {
                $request.IncludeUnknownEnumMembers = $true
            } else {
                Write-Warning "Backup: $type asks for the header '$($header.Name)', which Invoke-MtGraphRequest cannot send. It is read without it."
            }
        }
    }

    if ($query.Count) { $request.QueryParameters = $query }

    try {
        $items = @(Invoke-MtGraphRequest @request)
    } catch {
        $errorInfo = Get-MtBackupGraphError -ErrorRecord $_
        $result.Status = $errorInfo.Reason
        $gaps.Add([ordered]@{ type = $type; key = $null; reason = $errorInfo.Reason; detail = $errorInfo.Detail })
        return $result
    }

    # The text of a top-level property of the object: a string as it is, anything else as JSON. $null when absent.
    $readText = {
        param($Node, [string] $Name)
        if (-not $Name -or $Node -isnot [System.Text.Json.Nodes.JsonObject]) { return $null }
        $propertyNode = $null
        if (-not $Node.TryGetPropertyValue($Name, [ref] $propertyNode) -or $null -eq $propertyNode) { return $null }
        if ($propertyNode.GetValueKind() -eq [System.Text.Json.JsonValueKind]::String) { return $propertyNode.GetValue[string]() }
        return $propertyNode.ToJsonString()
    }

    $keyProperty = [string]$Entry.key
    $nameProperty = [string]$Entry.name
    foreach ($item in $items) {
        if ([string]::IsNullOrWhiteSpace($item)) { continue }
        $value = ConvertTo-MtBackupNode -Json $item -RemoveAnnotation
        if ($source.singleton) {
            $key = ''
        } else {
            $key = & $readText $value $keyProperty
            if ([string]::IsNullOrEmpty($key)) {
                $result.Status = 'partial'
                $gaps.Add([ordered]@{ type = $type; key = $null; reason = 'failed'; detail = "An object has no value for its key property '$keyProperty'. It was not stored." })
                continue
            }
        }
        $name = & $readText $value $nameProperty
        if ($null -eq $name) { $name = if ($source.singleton) { [string]$Entry.displayName } else { $key } }
        $objects.Add([pscustomobject]@{ Key = $key; Name = $name; Value = $value })
    }

    foreach ($child in @($Entry.children | Where-Object { $_ })) {
        $childValues = Read-MtBackupGraphChild -Child $child -ParentKey ([string[]]@($objects.Key)) -DefaultApiVersion $apiVersion
        foreach ($object in $objects) {
            $childValue = $childValues[$object.Key]
            if ($null -eq $childValue) { continue }
            if ($childValue.Error) {
                $result.Status = 'partial'
                $gaps.Add([ordered]@{ type = $type; key = $object.Key; reason = $childValue.Error.Reason; detail = "$($child.property): $($childValue.Error.Detail)" })
                continue
            }
            if ($object.Value -is [System.Text.Json.Nodes.JsonObject]) { $object.Value[[string]$child.property] = $childValue.Value }
        }
    }
    return $result
}
