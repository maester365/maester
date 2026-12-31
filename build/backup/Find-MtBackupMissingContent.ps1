<#
.SYNOPSIS
Finds backup catalogue types whose list leaves out content that Graph returns only when one object is read by id.

.DESCRIPTION
Backup-MtTenant stores the objects of a Graph type as the list returns them, unless the catalogue entry sets
source.readEach. Some Graph lists leave out part of each object (the content of an Intune script) or return it empty,
with no error, so the backup says complete while the content is missing.

This reads each enabled Graph type of the connected tenant the way the backup does, reads the first objects again by
id, and returns one row for each property that only the read by id fills in. Add ReadEach = $true to the type in
catalogue-overrides.psd1 for each row that is configuration.

It only reads. A type with no objects in the tenant can't be compared: it is listed with -Verbose, as is a type whose
list can't be read. Relationships Graph never returns with the object (the apps of an app protection policy) are not
found this way: they need a child in the catalogue.

.PARAMETER Type
The catalogue types to check, such as intune/device-health-script. Wildcards are allowed. Default: all.

.PARAMETER SampleSize
The number of objects of each type to read again by id. One object of each @odata.type is read first.

.PARAMETER IncludeReadEach
Check the types that already set readEach too, to see what they add.

.EXAMPLE
Import-Module ./powershell/Maester.psd1; Connect-Maester
./build/backup/Find-MtBackupMissingContent.ps1 -Verbose

Lists the content the backup would miss in the connected tenant.
#>
[CmdletBinding()]
[OutputType([pscustomobject])]
param(
    [Parameter()]
    [string[]] $Type = '*',

    [Parameter()]
    [ValidateRange(1, 50)]
    [int] $SampleSize = 3,

    [Parameter()]
    [switch] $IncludeReadEach
)

function Test-Empty {
    param($Value)
    if ($null -eq $Value) { return $true }
    if ($Value -is [string]) { return $Value -eq '' }
    if ($Value -is [System.Collections.ICollection]) { return $Value.Count -eq 0 }
    return $false
}

# The dotted names of the values $Single holds and $Listed does not. Values that only differ are not reported: some
# properties change on every read.
function Find-Missing {
    param($Listed, $Single, [string] $Prefix)
    foreach ($name in @($Single.Keys)) {
        if ($name.Contains('@odata') -or (Test-Empty $Single[$name])) { continue }
        if (Test-Empty $Listed[$name]) { "$Prefix$name"; continue }
        if ($Single[$name] -is [System.Collections.IDictionary] -and $Listed[$name] -is [System.Collections.IDictionary]) {
            Find-Missing -Listed $Listed[$name] -Single $Single[$name] -Prefix "$Prefix$name."
        } elseif ($Single[$name] -is [System.Collections.IList] -and $Listed[$name] -is [System.Collections.IList]) {
            # The entries of a list, by id, or by position for entries without one.
            for ($i = 0; $i -lt $Single[$name].Count; $i++) {
                $entry = $Single[$name][$i]
                if ($entry -isnot [System.Collections.IDictionary]) { continue }
                $other = if ($entry['id']) { $Listed[$name] | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['id'] -eq $entry['id'] } | Select-Object -First 1 }
                elseif ($i -lt $Listed[$name].Count) { $Listed[$name][$i] }
                if ($other -is [System.Collections.IDictionary]) { Find-Missing -Listed $other -Single $entry -Prefix "$Prefix$name[]." }
            }
        }
    }
}

$entries = @(Get-MtBackupCatalogue | Where-Object {
        $entry = $_
        $entry.enabled -and $entry.source.kind -eq 'graph' -and -not $entry.source.singleton -and -not $entry.source.keys -and
        ($IncludeReadEach -or -not $entry.source.readEach) -and @($Type | Where-Object { $entry.type -like $_ }).Count -gt 0
    })

foreach ($entry in $entries) {
    $source = $entry.source
    $request = @{ ApiVersion = $source.apiVersion; OutputType = 'Json' }
    if ($source.select) { $request.Select = [string[]]@($source.select) }
    $query = @{}
    if ($source.expand) { $query['$expand'] = @($source.expand) -join ',' }
    if ($query.Count) { $request.QueryParameters = $query }
    $listRequest = $request.Clone()
    if ($source.filter) { $listRequest.Filter = [string]$source.filter }
    if ($source.headers.ConsistencyLevel) { $listRequest.ConsistencyLevel = [string]$source.headers.ConsistencyLevel }
    # Graph answers an advanced query on directory objects only with $count=true as well, as in Read-MtBackupType.
    if ($listRequest.ConsistencyLevel -eq 'eventual') {
        $listRequest.QueryParameters = $query + @{ '$count' = 'true' }
    }

    $path = ([string]$source.path).Trim('/')
    try {
        $listed = @(Invoke-MtGraphRequest -RelativeUri $path @listRequest -DisablePaging -ErrorAction Stop | Where-Object { $_ } |
                ForEach-Object { ConvertFrom-Json -InputObject $_ -AsHashtable })
    } catch {
        Write-Verbose "$($entry.type): the list could not be read: $($_.Exception.Message)"
        continue
    }
    $listed = @($listed | Where-Object { $_[$entry.key] })
    if ($listed.Count -eq 0) {
        Write-Verbose "$($entry.type): no objects in this tenant, nothing to compare."
        continue
    }

    # One object of each @odata.type first, because each can leave out something else.
    $groups = @($listed | Group-Object { [string]$_['@odata.type'] })
    $sample = @(@($groups | ForEach-Object { $_.Group[0] }) + @($groups | ForEach-Object { $_.Group | Select-Object -Skip 1 }) | Select-Object -First $SampleSize)
    $children = @($entry.children | ForEach-Object property)
    $missing = [System.Collections.Generic.SortedSet[string]]::new()
    foreach ($object in $sample) {
        try {
            $single = @(Invoke-MtGraphRequest -RelativeUri "$path/$([uri]::EscapeDataString([string]$object[$entry.key]))" @request -ErrorAction Stop)[0]
        } catch {
            Write-Verbose "$($entry.type): an object could not be read by id: $($_.Exception.Message)"
            continue
        }
        if (-not $single) { continue }
        foreach ($name in @(Find-Missing -Listed $object -Single (ConvertFrom-Json -InputObject $single -AsHashtable) -Prefix '')) {
            # A child of the entry is read on its own.
            if ($children -notcontains $name) { $null = $missing.Add($name) }
        }
    }
    foreach ($name in $missing) { [pscustomobject]@{ Type = $entry.type; Property = $name; ReadEach = [bool]$source.readEach } }
}
