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

    A failed list read is a gap for the type, with the status Get-MtBackupGraphError gives it, unless the error is one
    the source's ignoreErrors lists (Test-MtBackupIgnoredError): then nothing is configured, and the type is complete
    with no objects. An error the source's notLicensedErrors lists (same forms) is a notLicensed gap, whatever status
    Get-MtBackupGraphError gives it: an API that answers a tenant with no licence for the feature with an error that
    otherwise means a missing permission. A failed child read is a gap for its parent, the object is kept without that child, and the type
    is partial.

    A source with keys is an API with no list operation: each key is read on its own as path/{key} (batched like a
    child, Read-MtBackupGraphChild). A key whose read fails with an error in ignoreErrors is not configured and is left
    out; any other failure is a gap for that key and the type is partial, or, when every key failed for the same
    reason, the type gets that status and one gap.

    With -CloudOnly, an entry whose source has cloudOnly leaves out the objects synced from on-premises Active
    Directory (Backup-MtTenant -CloudUsersAndGroupsOnly): with cloudOnly.filter Graph leaves them out (the filter is
    added to the source's own, and sent as an advanced query with $count=true), so their children are never read;
    with cloudOnly.property they are read and then left out, the objects where that boolean property is true.

    .EXAMPLE
    Read-MtBackupType -Entry (Get-MtBackupCatalogue -Type 'entra/named-location')

    Returns the named locations of the connected tenant.

    .EXAMPLE
    Read-MtBackupType -Entry (Get-MtBackupCatalogue -Type 'entra/group') -CloudOnly

    Returns the groups of the connected tenant that are not synced from on-premises Active Directory, with their
    members and owners.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The catalogue entry, from Get-MtBackupCatalogue. Its source kind must be graph.
        [Parameter(Mandatory)]
        [object] $Entry,

        # Leave out the objects synced from on-premises Active Directory, as the entry's source.cloudOnly says.
        [Parameter()]
        [switch] $CloudOnly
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
    # The page size of a large list (the directory tier): fewer, larger pages. Invoke-MtGraphRequest follows every page.
    if ($source.top) { $query['$top'] = [string]$source.top }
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

    # -CloudUsersAndGroupsOnly: a filter Graph applies is an advanced query on directory objects (ne), which Graph
    # answers only with ConsistencyLevel: eventual and $count=true; a property is checked on each object read.
    $cloudOnlyProperty = $null
    if ($CloudOnly -and $source.cloudOnly) {
        if ($source.cloudOnly.filter) {
            $cloudFilter = [string]$source.cloudOnly.filter
            $request.Filter = if ($request.Filter) { "($($request.Filter)) and ($cloudFilter)" } else { $cloudFilter }
            $request.ConsistencyLevel = 'eventual'
            $query['$count'] = 'true'
        } elseif ($source.cloudOnly.property) {
            $cloudOnlyProperty = [string]$source.cloudOnly.property
        }
    }

    if ($query.Count) { $request.QueryParameters = $query }

    $ignoreErrors = [string[]]@($source.ignoreErrors | Where-Object { $_ })
    $notLicensedErrors = [string[]]@($source.notLicensedErrors | Where-Object { $_ })
    # An error the entry says means no licence for the feature is a notLicensed gap, not forbidden or failed.
    $setLicenceReason = {
        param($ErrorInfo)
        if ($notLicensedErrors.Count -gt 0 -and $ErrorInfo.Reason -ne 'notLicensed' -and (Test-MtBackupIgnoredError -ErrorInfo $ErrorInfo -IgnoreError $notLicensedErrors)) {
            $ErrorInfo.Reason = 'notLicensed'
            $ErrorInfo.Detail = "$($ErrorInfo.Detail) The catalogue reads this error as no licence for the feature; check the permission if the tenant has one."
        }
    }
    $sourceKeys = [string[]]@($source.keys | Where-Object { $_ })
    if ($sourceKeys.Count -gt 0) {
        # No list operation: each key is read as path/{key}, like a single child of parents with those keys.
        $keyRead = [pscustomobject]@{
            property = 'value'; path = "$(([string]$source.path).TrimEnd('/'))/{id}"; apiVersion = $apiVersion
            select = $source.select; single = $true; ids = $false; ignoreErrors = $ignoreErrors
        }
        $keyValues = Read-MtBackupGraphChild -Child $keyRead -ParentKey $sourceKeys -DefaultApiVersion $apiVersion
        $keyErrors = @(foreach ($key in $sourceKeys) { if ($keyValues[$key].Error) { [pscustomobject]@{ Key = $key; Error = $keyValues[$key].Error } } })
        foreach ($keyError in $keyErrors) { & $setLicenceReason $keyError.Error }
        $reasons = @($keyErrors | ForEach-Object { $_.Error.Reason } | Sort-Object -Unique)
        if ($keyErrors.Count -eq $sourceKeys.Count -and $reasons.Count -eq 1) {
            $result.Status = $reasons[0]
            $gaps.Add([ordered]@{ type = $type; key = $null; reason = $reasons[0]; detail = $keyErrors[0].Error.Detail })
            return $result
        }
        foreach ($keyError in $keyErrors) {
            $result.Status = 'partial'
            $gaps.Add([ordered]@{ type = $type; key = $keyError.Key; reason = $keyError.Error.Reason; detail = $keyError.Error.Detail })
        }
        $items = @(foreach ($key in $sourceKeys) {
                $keyValue = $keyValues[$key].Value
                if ($null -ne $keyValue) { $keyValue.ToJsonString() }
            })
    } else {
        try {
            $items = @(Invoke-MtGraphRequest @request)
        } catch {
            $errorInfo = Get-MtBackupGraphError -ErrorRecord $_
            if ($ignoreErrors.Count -gt 0 -and (Test-MtBackupIgnoredError -ErrorInfo $errorInfo -IgnoreError $ignoreErrors)) {
                Write-Verbose "Backup: $type is not configured ($($errorInfo.Detail))."
                return $result
            }
            & $setLicenceReason $errorInfo
            $result.Status = $errorInfo.Reason
            $gaps.Add([ordered]@{ type = $type; key = $null; reason = $errorInfo.Reason; detail = $errorInfo.Detail })
            return $result
        }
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
    $leftOut = 0
    foreach ($item in $items) {
        if ([string]::IsNullOrWhiteSpace($item)) { continue }
        $value = ConvertTo-MtBackupNode -Json $item -RemoveAnnotation
        if ($cloudOnlyProperty -and $value -is [System.Text.Json.Nodes.JsonObject]) {
            $syncNode = $null
            if ($value.TryGetPropertyValue($cloudOnlyProperty, [ref] $syncNode) -and $null -ne $syncNode -and
                $syncNode.GetValueKind() -eq [System.Text.Json.JsonValueKind]::True) {
                $leftOut++
                continue
            }
        }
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

    if ($cloudOnlyProperty) { Write-Verbose "Backup: $type left out $leftOut object(s) synced from on-premises Active Directory ($cloudOnlyProperty is true)." }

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
