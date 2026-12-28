function Read-MtBackupServiceType {
    <#
    .SYNOPSIS
    Internal: Reads every object of one cmdlet catalogue entry (Exchange Online, Security & Compliance or Teams) over
    REST, for Backup-MtTenant.

    .DESCRIPTION
    Runs the entry's cmdlet with Invoke-MtServiceCommand -Raw, the admin REST API that the services' PowerShell modules
    use, with the token Set-MtServiceToken (or Connect-Maester -UseRest) kept. No module is loaded. Each row is stored
    as the JSON the service sent, like a Graph object, with the type annotations the admin API puts beside a value
    ("Guid@data.type", "Guid@odata.type") left out: they describe the transport, not the setting. A hashtable, which
    the admin API sends as a list of {_key, _value} entries in no fixed order, is stored as a JSON object
    (ConvertFrom-MtBackupServiceHashtable), as the module returns a hashtable, so a read in another order is not a
    change. Writes nothing: Backup-MtTenant writes the objects it returns.

    Returns the same shape as Read-MtBackupType: Type, Status (complete, failed, notLicensed or forbidden), Objects
    (Key, Name, Value: a System.Text.Json node), Gaps (type, key, reason, detail), Refs (none), Delta ($null) and
    KeepLink.

    A failed read is a gap for the type, with the status Get-MtBackupGraphError gives it, unless the error is one the
    source's ignoreErrors lists (Test-MtBackupIgnoredError): then nothing is configured, and the type is complete with
    no objects.

    .EXAMPLE
    Read-MtBackupServiceType -Entry (Get-MtBackupCatalogue -Type 'exchange/remote-domain')

    Returns the remote domains of the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The catalogue entry, from Get-MtBackupCatalogue. Its source kind must be cmdlet.
        [Parameter(Mandatory)]
        [object] $Entry,

        # The error of a background read of the entry (Receive-MtBackupServiceRead). With it the service is not asked
        # again: the error is the type's gap.
        [Parameter()]
        [AllowNull()]
        [System.Management.Automation.ErrorRecord] $Failure
    )

    $type = [string]$Entry.type
    $source = $Entry.source
    $gaps = [System.Collections.Generic.List[object]]::new()
    $objects = [System.Collections.Generic.List[object]]::new()
    $result = [pscustomobject]@{
        Type = $type; Status = 'complete'; Objects = $objects; Gaps = $gaps
        Refs = [System.Collections.Generic.List[object]]::new(); Delta = $null; KeepLink = $true
    }

    $service = Get-MtBackupServiceConnectionName -Entry $Entry
    if (-not $service) { throw "$type is read with a cmdlet on the '$($source.endpoint)' endpoint, which Backup-MtTenant cannot read." }
    $parameters = @{}
    if ($source.parameters) {
        foreach ($parameter in $source.parameters.PSObject.Properties) { $parameters[$parameter.Name] = $parameter.Value }
    }

    try {
        Update-MtBackupView -Phase list
        if ($Failure) { throw $Failure }
        $pages = @(Invoke-MtServiceCommand -Service $service -Command ([string]$source.command) -Parameters $parameters -Raw)
    } catch {
        $errorInfo = Get-MtBackupGraphError -ErrorRecord $_
        $ignoreErrors = [string[]]@($source.ignoreErrors | Where-Object { $_ })
        if ($ignoreErrors.Count -gt 0 -and (Test-MtBackupIgnoredError -ErrorInfo $errorInfo -IgnoreError $ignoreErrors)) {
            Write-Verbose "Backup: $type is not configured ($($errorInfo.Detail))."
            return $result
        }
        $result.Status = $errorInfo.Reason
        $gaps.Add([ordered]@{ type = $type; key = $null; reason = $errorInfo.Reason; detail = $errorInfo.Detail })
        return $result
    }

    $keyProperty = [string]$Entry.key
    $nameProperty = [string]$Entry.name
    foreach ($page in $pages) {
        if ([string]::IsNullOrWhiteSpace($page)) { continue }
        $document = [System.Text.Json.Nodes.JsonNode]::Parse($page)
        # Exchange pages hold their rows in value; Teams answers with an array, or with one object for a singleton. A
        # JSON object is enumerable (its properties), so the rows are listed explicitly, never unrolled by PowerShell.
        $rows = [System.Collections.Generic.List[System.Text.Json.Nodes.JsonNode]]::new()
        $list = $null
        if ($document -is [System.Text.Json.Nodes.JsonObject] -and $document.ContainsKey('value')) { $list = $document['value'] }
        elseif ($document -is [System.Text.Json.Nodes.JsonArray]) { $list = $document }
        if ($list -is [System.Text.Json.Nodes.JsonArray]) {
            for ($i = 0; $i -lt $list.Count; $i++) { $rows.Add($list[$i]) }
        } elseif ($null -eq $list) {
            $rows.Add($document)
        }
        foreach ($row in $rows) {
            if ($row -isnot [System.Text.Json.Nodes.JsonObject]) { continue }
            # Detached from the page, so each object is a node of its own.
            $value = ConvertTo-MtBackupNode -Json $row.ToJsonString()
            $names = @(foreach ($property in $value) { $property.Key })
            foreach ($name in $names) {
                if ($name.EndsWith('@data.type', [System.StringComparison]::Ordinal) -or $name.EndsWith('@odata.type', [System.StringComparison]::Ordinal) -or
                    $name.StartsWith('@', [System.StringComparison]::Ordinal)) {
                    $null = $value.Remove($name)
                }
            }
            $value = ConvertFrom-MtBackupServiceHashtable -Node $value
            $key = ''
            if (-not $source.singleton) {
                $key = Get-MtBackupNodeText -Node $value -Name $keyProperty
                if ([string]::IsNullOrEmpty($key)) {
                    $result.Status = 'partial'
                    $gaps.Add([ordered]@{ type = $type; key = $null; reason = 'failed'; detail = "An object has no value for its key property '$keyProperty'. It was not stored." })
                    continue
                }
            }
            $name = Get-MtBackupNodeText -Node $value -Name $nameProperty
            if ([string]::IsNullOrEmpty($name)) { $name = if ($source.singleton) { [string]$Entry.displayName } else { $key } }
            $objects.Add([pscustomobject]@{ Key = $key; Name = $name; Value = $value })
        }
    }
    # A singleton is one object. A service that answers with several (Teams keeps one per scope) keeps the first.
    if ($source.singleton -and $objects.Count -gt 1) {
        Write-Verbose "Backup: $type is a singleton, but the service returned $($objects.Count) objects. The first is stored."
        $first = $objects[0]
        $objects.Clear()
        $objects.Add($first)
    }
    return $result
}
