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

    A source with readEach is an API whose list leaves out part of each object (a lifecycle workflow's tasks and
    executionConditions): each object the list returns is read again as path/{key}, with the source's $select and
    $expand (batched like a child), and stored as that read returns it. An object whose read answers HTTP 404 was
    deleted since the list was read and is left out; any other failure keeps the object as the list returned it, with
    a gap for it, and the type is partial.

    With -CloudOnly, an entry whose source has cloudOnly leaves out the objects synced from on-premises Active
    Directory (Backup-MtTenant -CloudUsersAndGroupsOnly): with cloudOnly.filter Graph leaves them out (the filter is
    added to the source's own, and sent as an advanced query with $count=true), so their children are never read;
    with cloudOnly.property they are read and then left out, the objects where that boolean property is true.

    .EXAMPLE
    Read-MtBackupType -Entry (Get-MtBackupCatalogue -Type 'entra/named-location-policy')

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
        [switch] $CloudOnly,

        # For an entry with source.delta.incremental: the snapshot to read the changes since (Get-MtBackupDeltaBase).
        # Without it, or when the incremental read fails, the type is read in full.
        [Parameter()]
        [object] $DeltaBase,

        # The store, from Get-MtBackupStore, to read the previous objects of an incremental read from.
        [Parameter()]
        [object] $Store
    )

    $type = [string]$Entry.type
    $source = $Entry.source
    $apiVersion = if ($source.apiVersion) { [string]$source.apiVersion } else { 'v1.0' }
    $gaps = [System.Collections.Generic.List[object]]::new()
    $objects = [System.Collections.Generic.List[object]]::new()
    # Refs: the objects of an incremental read that did not change, as the previous snapshot lists them (written already).
    $refs = [System.Collections.Generic.List[object]]::new()
    $result = [pscustomobject]@{ Type = $type; Status = 'complete'; Objects = $objects; Gaps = $gaps; Refs = $refs; Delta = $null; KeepLink = $true }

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
    # The property that marks a synced object, checked on the objects read without the filter (an incremental read).
    $cloudOnlyCheck = if ($CloudOnly -and $source.cloudOnly -and $source.cloudOnly.property) { [string]$source.cloudOnly.property } else { $null }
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
    # The text of a top-level property of the object: a string as it is, anything else as JSON. $null when absent.
    $readText = {
        param($Node, [string] $Name)
        if (-not $Name -or $Node -isnot [System.Text.Json.Nodes.JsonObject]) { return $null }
        $propertyNode = $null
        if (-not $Node.TryGetPropertyValue($Name, [ref] $propertyNode) -or $null -eq $propertyNode) { return $null }
        if ($propertyNode.GetValueKind() -eq [System.Text.Json.JsonValueKind]::String) { return $propertyNode.GetValue[string]() }
        return $propertyNode.ToJsonString()
    }

    # True when the object is synced from on-premises AD and -CloudUsersAndGroupsOnly leaves it out.
    $isSynced = {
        param($Node, [string] $Property)
        if (-not $Property -or $Node -isnot [System.Text.Json.Nodes.JsonObject]) { return $false }
        $syncNode = $null
        return ($Node.TryGetPropertyValue($Property, [ref] $syncNode) -and $null -ne $syncNode -and
            $syncNode.GetValueKind() -eq [System.Text.Json.JsonValueKind]::True)
    }
    # The sorted ids of a relationship, as a child with ids: true stores them.
    $toIdArray = {
        param($Ids)
        [string[]] $sorted = @($Ids | Where-Object { $_ })
        [System.Array]::Sort($sorted, [System.StringComparer]::Ordinal)
        $array = [System.Text.Json.Nodes.JsonArray]::new()
        foreach ($id in $sorted) { $array.Add([System.Text.Json.Nodes.JsonValue]::Create([string]$id)) }
        Write-Output -InputObject $array -NoEnumerate
    }

    $sourceKeys = [string[]]@($source.keys | Where-Object { $_ })
    $keyProperty = [string]$Entry.key
    $nameProperty = [string]$Entry.name

    # A Graph delta query (source.delta): the children it returns inline (members, owners) are read from it, not once
    # per object, and an incremental entry keeps its delta link so the next run reads only what changed.
    $deltaSpec = if (-not $source.singleton -and $sourceKeys.Count -eq 0 -and $source.delta) { $source.delta } else { $null }
    $deltaChildren = @(if ($deltaSpec) { @($Entry.children | Where-Object { $_ -and $_.ids -and @($deltaSpec.select) -contains [string]$_.property }) })
    $deltaChildNames = [string[]]@($deltaChildren | ForEach-Object { [string]$_.property })
    $deltaRead = $null

    if ($deltaSpec -and $DeltaBase -and $deltaSpec.incremental -eq $true) {
        $filledCache = $false
        try {
            Update-MtBackupView -Phase changes
            $changeRead = Read-MtBackupDelta -Entry $Entry -Link $DeltaBase.Link
            # From here on the attempt reads objects and their children by id, which the session cache keeps.
            $filledCache = $true
            if ([string]::IsNullOrEmpty($changeRead.DeltaLink)) { throw 'Graph sent no delta link on the last page.' }
            # The total an incremental read shows is the changes the delta query returned, not the objects of the tenant.
            Update-MtBackupView -Total $changeRead.Changes.Count -TotalKind changes -Changes $changeRead.Changes.Count

            $previous = @{}
            foreach ($ref in @($DeltaBase.Record.objects)) { if ($ref) { $previous[[string]$ref.key] = $ref } }
            [string[]] $changedKeys = @(foreach ($id in $changeRead.Changes.Keys) { if (-not $changeRead.Changes[$id].Removed) { $id } })

            # A changed object is read again by its id, as the list reads it ($select, $expand), so it has the same shape
            # as one a full read stores; the delta entry itself leaves out what was never set.
            $objectRead = [pscustomobject]@{
                property = 'object'; path = "$(([string]$source.path).TrimEnd('/'))/{id}"; apiVersion = $apiVersion
                select = $source.select; expand = $source.expand; single = $true; ids = $false; ignoreErrors = @('404')
            }
            if ($changedKeys.Count -gt 0) { Update-MtBackupView -Phase reread -Detail "$($changedKeys.Count)" }
            $values = Read-MtBackupGraphChild -Child $objectRead -ParentKey $changedKeys -DefaultApiVersion $apiVersion
            foreach ($id in $changedKeys) {
                $reread = $values[$id]
                # Any failure but 404 makes the change set incomplete: the type is read in full instead.
                if ($reread.Error) { throw "$($id): $($reread.Error.Detail)" }
                # Not found: deleted since the delta read.
                if ($null -eq $reread.Value) { continue }
                if (& $isSynced $reread.Value $cloudOnlyCheck) { continue }
                $key = & $readText $reread.Value $keyProperty
                if ([string]::IsNullOrEmpty($key)) { throw "The object read again for '$id' has no value for its key property '$keyProperty'." }
                $name = & $readText $reread.Value $nameProperty
                if ($null -eq $name) { $name = $key }
                $objects.Add([pscustomobject]@{ Key = $key; Name = $name; Value = $reread.Value })
            }

            # The children of the changed objects. A delta child of an object the previous snapshot has is that
            # snapshot's ids with the changes applied; any other child, and a delta child of an object new to the
            # snapshot (created, or back in scope, whose delta entry need not list every member), is read per object.
            $perObject = @{}
            foreach ($child in @($Entry.children | Where-Object { $_ })) {
                $property = [string]$child.property
                $isDeltaChild = $deltaChildNames -contains $property
                $readKeys = [System.Collections.Generic.List[string]]::new()
                foreach ($object in $objects) {
                    if (-not $isDeltaChild -or -not $previous.ContainsKey($object.Key)) { $readKeys.Add($object.Key) }
                }
                if ($readKeys.Count) { Update-MtBackupView -Phase children -Detail "$property of $($readKeys.Count) object$(if ($readKeys.Count -ne 1) { 's' })" }
                $perObject[$property] = if ($readKeys.Count) { Read-MtBackupGraphChild -Child $child -ParentKey ([string[]]$readKeys) -DefaultApiVersion $apiVersion } else { @{} }
            }
            foreach ($object in $objects) {
                $previousObject = $null
                if ($previous.ContainsKey($object.Key) -and $deltaChildNames.Count -gt 0) {
                    $envelope = [System.Text.Json.Nodes.JsonNode]::Parse((Read-MtBackupObject -Store $Store -Sha256 ([string]$previous[$object.Key].sha256)))
                    $previousObject = $envelope['object']
                }
                foreach ($child in @($Entry.children | Where-Object { $_ })) {
                    $property = [string]$child.property
                    $childValue = $perObject[$property][$object.Key]
                    if ($null -ne $childValue) {
                        if ($childValue.Error) {
                            $result.Status = 'partial'
                            $gaps.Add([ordered]@{ type = $type; key = $object.Key; reason = $childValue.Error.Reason; detail = "$($property): $($childValue.Error.Detail)" })
                            continue
                        }
                        $object.Value[$property] = $childValue.Value
                        continue
                    }
                    # A delta child: the previous ids, with what the delta read added and took away.
                    $ids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
                    # Assigned, not from an if expression, which would unroll the array.
                    $previousIds = $null
                    if ($previousObject -is [System.Text.Json.Nodes.JsonObject]) { $previousIds = $previousObject[$property] }
                    if ($previousIds -isnot [System.Text.Json.Nodes.JsonArray]) { throw "The previous snapshot's $type '$($object.Key)' has no $property." }
                    foreach ($idNode in $previousIds) { if ($idNode) { $null = $ids.Add($idNode.GetValue[string]()) } }
                    $set = $changeRead.Changes[$object.Key].Children[$property]
                    if ($set) {
                        foreach ($id in $set.Remove) { $null = $ids.Remove($id) }
                        foreach ($id in $set.Add) { $null = $ids.Add($id) }
                    }
                    $object.Value[$property] = & $toIdArray $ids
                }
            }

            # Every object the delta read did not name is as the previous snapshot stored it. Its file must be in the
            # store (a store copied in part may lack it): the engine would refuse the manifest and end the whole run, so a
            # missing file makes this type read in full instead.
            foreach ($key in $previous.Keys) {
                if ($changeRead.Changes.Contains($key)) { continue }
                $ref = $previous[$key]
                if (-not (Test-MtBackupObject -Store $Store -Sha256 ([string]$ref.sha256))) { throw "The store has no file for the previous snapshot's $type '$key' ($($ref.sha256))." }
                $refs.Add([ordered]@{ key = [string]$ref.key; name = [string]$ref.name; sha256 = [string]$ref.sha256; contentHash = [string]$ref.contentHash })
            }
            $result.Delta = [ordered]@{ read = 'incremental'; link = $changeRead.DeltaLink; baseline = [string]$DeltaBase.Baseline; changes = $changeRead.Changes.Count; from = [string]$DeltaBase.SnapshotId }
            Write-Verbose "Backup: $type read incrementally since $($DeltaBase.SnapshotId): $($changeRead.Changes.Count) changed or removed, $($refs.Count) unchanged."
            return $result
        } catch {
            Write-Verbose "Backup: $type could not be read incrementally ($($_.Exception.Message)). It is read in full."
            $objects.Clear(); $refs.Clear(); $gaps.Clear(); $result.Status = 'complete'
            # The full read that follows can be answered from responses the incremental attempt just cached, which are
            # older than the link it gets: that link could skip a change those responses miss, so it is not kept. A
            # delta query that failed (an expired token) cached nothing the full read asks for, so its link is kept.
            if ($filledCache) { $result.KeepLink = $false }
            Update-MtBackupView -FullRead
        }
    }

    # -CloudUsersAndGroupsOnly with a filter Graph applies: a delta query takes no such filter (only by id), so its
    # relationships would come for every object, synced ones too. The children are read for the objects the filtered
    # list returns, and an incremental entry asks the delta query only for its link, which the next run continues from
    # (the changes of synced objects it names are left out there by cloudOnly.property).
    $useDeltaChildren = $deltaChildNames.Count -gt 0 -and -not ($CloudOnly -and $source.cloudOnly -and $source.cloudOnly.filter)
    if ($deltaSpec -and ($useDeltaChildren -or $deltaSpec.incremental -eq $true)) {
        # Read before the list, so a change made while the list is read shows in the next incremental run: every object
        # the list returns is at least as new as the link (unless the session cache answers the list, see
        # Test-MtBackupCachedRead, in which case Backup-MtTenant keeps no link).
        try {
            Update-MtBackupView -Phase delta -Detail $(if ($useDeltaChildren) { "with $($deltaChildNames -join ', ')" } else { 'its delta link' })
            $deltaRead = Read-MtBackupDelta -Entry $Entry -Latest:(-not $useDeltaChildren)
        } catch {
            $deltaInfo = Get-MtBackupGraphError -ErrorRecord $_
            Write-Verbose "Backup: the delta query of $type failed ($($deltaInfo.Detail)). Its children are read per object, and the next run reads it in full."
            $deltaRead = $null
        }
        if ($deltaRead) {
            $result.Delta = [ordered]@{ read = 'full'; link = $deltaRead.DeltaLink; baseline = $null; changes = $null; from = $null }
        }
    }

    if ($sourceKeys.Count -gt 0) {
        # No list operation: each key is read as path/{key}, like a single child of parents with those keys.
        $keyRead = [pscustomobject]@{
            property = 'value'; path = "$(([string]$source.path).TrimEnd('/'))/{id}"; apiVersion = $apiVersion
            select = $source.select; single = $true; ids = $false; ignoreErrors = $ignoreErrors
        }
        Update-MtBackupView -Phase list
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
            Update-MtBackupView -Phase list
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

    # source.readEach: the list leaves out part of each object (a lifecycle workflow's tasks and executionConditions), so
    # each object is read again as path/{key}, with the source's $select and $expand, and stored as that read returns it.
    if ($source.readEach -eq $true -and -not $source.singleton -and $sourceKeys.Count -eq 0 -and $objects.Count -gt 0) {
        $eachRead = [pscustomobject]@{
            property = 'object'; path = "$(([string]$source.path).TrimEnd('/'))/{id}"; apiVersion = $apiVersion
            select = $source.select; expand = $source.expand; single = $true; ids = $false; ignoreErrors = @()
        }
        Update-MtBackupView -Phase children -Detail "$($objects.Count) object$(if ($objects.Count -ne 1) { 's' }) in full"
        $eachValues = Read-MtBackupGraphChild -Child $eachRead -ParentKey ([string[]]@($objects.Key)) -DefaultApiVersion $apiVersion
        $listed = @($objects)
        $objects.Clear()
        foreach ($object in $listed) {
            $eachValue = $eachValues[$object.Key]
            # Not found (the HTTP status, never text in the message, which can hold an id with 404 in it): deleted since
            # the list was read.
            if ($eachValue.Error -and [string]$eachValue.Error.Status -eq '404') { continue }
            if ($eachValue.Error -or $null -eq $eachValue.Value) {
                # Kept as the list returned it, with a gap that says what is missing, as for a failed child read.
                $result.Status = 'partial'
                $reason = if ($eachValue.Error) { $eachValue.Error.Reason } else { 'failed' }
                $why = if ($eachValue.Error) { $eachValue.Error.Detail } else { 'Graph returned no object.' }
                $gaps.Add([ordered]@{ type = $type; key = $object.Key; reason = $reason; detail = "The object was read only from the list, which leaves out part of it: $why" })
                $objects.Add($object)
                continue
            }
            $name = & $readText $eachValue.Value $nameProperty
            if ($null -eq $name) { $name = $object.Key }
            $objects.Add([pscustomobject]@{ Key = $object.Key; Name = $name; Value = $eachValue.Value })
        }
    }

    foreach ($child in @($Entry.children | Where-Object { $_ })) {
        $property = [string]$child.property
        $childValues = @{}
        $readKeys = [string[]]@($objects.Key)
        if ($deltaRead -and $useDeltaChildren -and $deltaChildNames -contains $property) {
            # From the delta read: the ids it returned for each object. An object it did not return (created after it)
            # is read on its own.
            $readKeys = [string[]]@(foreach ($object in $objects) {
                    $change = $deltaRead.Changes[$object.Key]
                    if ($null -eq $change -or $change.Removed) { $object.Key; continue }
                    $set = $change.Children[$property]
                    $childValues[$object.Key] = @{ Value = (& $toIdArray $(if ($set) { $set.Add } else { @() })); Error = $null }
                })
        }
        if ($readKeys.Count -gt 0) {
            Update-MtBackupView -Phase children -Detail "$property of $($readKeys.Count) object$(if ($readKeys.Count -ne 1) { 's' })"
            $perObject = Read-MtBackupGraphChild -Child $child -ParentKey $readKeys -DefaultApiVersion $apiVersion
            foreach ($key in $perObject.Keys) { $childValues[$key] = $perObject[$key] }
        }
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
