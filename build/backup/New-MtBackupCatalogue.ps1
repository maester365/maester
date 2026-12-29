<#
.SYNOPSIS
    Writes the Maester Backup catalogue: one JSON file per configuration type under powershell/assets/backup/catalogue.

.DESCRIPTION
    The catalogue lists what Maester Backup reads from a tenant (docs/proposals/maester-backup.md, section 1). This
    script builds it from three sources of API shapes and writes one file per type to
    powershell/assets/backup/catalogue/<service>/<name>.json:

      Microsoft365DSC (MIT)   every resource whose settings.json has mode Configuration: the cmdlet it was generated
                              from, the cmdlets it calls and its application read permissions, and
                              Utilities/cmdlet-mapping.json for the Graph URI and API version of each Graph cmdlet.
                              Resources with mode Data (users, groups, apps, mailboxes, sites, teams...) are left out;
                              a directory-tier extra names the ones whose objects it reads (M365Dsc).
      catalogue-overrides.psd1  the facts the Microsoft365DSC data does not hold: endpoints read with
                              Invoke-MgGraphRequest or a REST API, endpoints that need a parent id, merged types and their
                              names, children (several learned from EntraExporter), secrets to redact, restore hints, and
                              configuration endpoints CIPP, Maester's checks and the Zero Trust Assessment read that
                              Microsoft365DSC does not.
      this repository         the Graph paths Maester's own checks read (Invoke-MtGraphRequest -RelativeUri), so an
                              entry Maester already reads says so in learnedFrom.

    Only API shapes are taken from these projects (URLs, cmdlet names, permissions), never code.

    Resources that read the same endpoint (for example the 45 Intune resources that are subtypes of
    /deviceManagement/deviceConfigurations) become one entry, because Maester Backup stores the API's own object. A
    resource that reads several endpoints becomes several entries. Graph entries are enabled; a cmdlet entry is enabled when
    EnabledCmdletTypes in the overrides file names it (it was read over REST on a tenant), and REST entries are
    catalogued with enabled false unless the overrides enable them (Enabled = $true): Backup-MtTenant reads the REST
    entries on the azureResourceManager, fabric and powerPlatform endpoints. Directory-tier entries (users,
    groups, service principals and the other large data sets, from the Extras of the overrides file) are enabled too,
    each with the category Backup-MtTenant -Type accepts for it (Users, Groups...), and Backup-MtTenant reads them
    only when a run asks for them: -All, or -Type with their category or type.

    The script removes the catalogue folder's JSON files before it writes, so a type that is no longer produced
    disappears. It writes nothing when a Configuration resource has no source, a type name repeats or an override
    names a resource Microsoft365DSC does not have.

.PARAMETER M365DscPath
    The root of a Microsoft365DSC clone (the folder that holds Modules/ and Utilities/).

.PARAMETER OutputPath
    The catalogue folder. Defaults to powershell/assets/backup/catalogue in this repository.

.PARAMETER OverridesPath
    The overrides data file. Defaults to catalogue-overrides.psd1 beside this script.

.PARAMETER RepositoryRoot
    The root of this repository, searched for the Graph paths Maester already reads.

.EXAMPLE
    git clone https://github.com/microsoft/Microsoft365DSC /tmp/m365dsc
    ./build/backup/New-MtBackupCatalogue.ps1 -M365DscPath /tmp/m365dsc

    Rewrites the catalogue from a Microsoft365DSC clone. Run the unit tests afterwards:
    ./powershell/tests/pester.ps1 -Include 'BackupCatalogue*'
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Build script output for the console')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $M365DscPath,

    [string] $OutputPath = "$PSScriptRoot/../../powershell/assets/backup/catalogue",

    [string] $OverridesPath = "$PSScriptRoot/catalogue-overrides.psd1",

    [string] $RepositoryRoot = "$PSScriptRoot/../.."
)

$ErrorActionPreference = 'Stop'

$M365DscPath = (Resolve-Path -LiteralPath $M365DscPath).Path
$RepositoryRoot = (Resolve-Path -LiteralPath $RepositoryRoot).Path
$overrides = Import-PowerShellDataFile -LiteralPath $OverridesPath

#region Helpers

function ConvertTo-KebabCase {
    # ConditionalAccessPolicy -> conditional-access-policy; AppProtectionPolicyiOS -> app-protection-policy-ios.
    param([Parameter(Mandatory)] [string] $Name)
    $text = $Name
    foreach ($pair in $overrides.KebabWords) { $text = $text.Replace($pair.From, $pair.To) }
    $text = $text -creplace '([a-z0-9])([A-Z])', '$1-$2' -creplace '([A-Z]+)([A-Z][a-z])', '$1-$2'
    ($text.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
}

function ConvertTo-DisplayName {
    # conditional-access-policy -> Conditional Access policy, using the word list in the overrides file.
    param([Parameter(Mandatory)] [string] $Kebab)
    $words = foreach ($word in $Kebab.Split('-')) {
        if ($overrides.DisplayWords.ContainsKey($word)) { $overrides.DisplayWords[$word] } else { $word }
    }
    $text = $words -join ' '
    foreach ($pair in $overrides.DisplayPhrases.GetEnumerator()) { $text = $text -creplace "\b$($pair.Key)\b", $pair.Value }
    $text.Substring(0, 1).ToUpperInvariant() + $text.Substring(1)
}

function Get-ApplicationReadPermission {
    # The application read permissions of one permission group (graph, sharepoint, ...) in a settings.json.
    param($Settings, [string[]] $Group)
    $permissions = $Settings.permissions
    if ($null -eq $permissions) { return @() }
    foreach ($name in $permissions.PSObject.Properties.Name) {
        if ($Group -and $name -notin $Group) { continue }
        $application = $permissions.$name.PSObject.Properties['application']
        if (-not $application -or -not $application.Value.PSObject.Properties['read']) { continue }
        foreach ($entry in @($application.Value.read)) { if ($entry.name) { [string]$entry.name } }
    }
}

function Get-KeyProperty {
    # The [DscProperty(Key)] properties a Microsoft365DSC class resource declares.
    param([string] $ModulePath)
    if (-not (Test-Path -LiteralPath $ModulePath)) { return @() }
    $text = [System.IO.File]::ReadAllText($ModulePath)
    [regex]::Matches($text, '\[DscProperty\(Key\)\](?:\s*\[[^\]]*(?:\([^)]*\))?[^\]]*\])*\s*\$([A-Za-z]+)') | ForEach-Object { $_.Groups[1].Value }
}

function ConvertTo-PathKey {
    # How two paths are compared: no leading slash, no query, lowercase.
    param([string] $Path)
    (($Path -replace '^/+', '') -replace '[?(].*$', '').TrimEnd('/').ToLowerInvariant()
}

function Copy-Hashtable {
    param($Value)
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        # A plain hashtable from the overrides file has no fixed key order (string hashes differ per
        # process), so its keys are sorted to keep the output the same on every run.
        $keys = if ($Value -is [System.Collections.Specialized.OrderedDictionary]) { @($Value.Keys) } else { @($Value.Keys | Sort-Object { [string] $_ } -CaseSensitive -Culture 'en-US') }
        foreach ($key in $keys) { $copy[$key] = Copy-Hashtable $Value[$key] }
        return $copy
    }
    if ($Value -is [array]) { return , @($Value | ForEach-Object { Copy-Hashtable $_ }) }
    $Value
}

#endregion

#region Read Microsoft365DSC

$mappingFile = Join-Path $M365DscPath 'Utilities/cmdlet-mapping.json'
$resourceRoot = Join-Path $M365DscPath 'Modules/Microsoft365DSC/DscResources'
if (-not (Test-Path -LiteralPath $mappingFile) -or -not (Test-Path -LiteralPath $resourceRoot)) {
    throw "$M365DscPath is not a Microsoft365DSC clone: Utilities/cmdlet-mapping.json or Modules/Microsoft365DSC/DscResources is missing."
}
$cmdletMapping = Get-Content -LiteralPath $mappingFile -Raw | ConvertFrom-Json -AsHashtable

# Every GET URI the Graph SDK cmdlets read, so a list endpoint can tell whether it has an assignments navigation.
$graphGetUris = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($cmdlet in $cmdletMapping.Values) {
    foreach ($variant in @($cmdlet.Variants)) {
        if ($variant.Method -eq 'GET') { $null = $graphGetUris.Add(($variant.URI -replace '\{[^}]+\}', '{id}')) }
    }
}

function Get-GraphListUri {
    # The list URI and API version of the Graph SDK cmdlet Get-<noun>, or $null.
    param([string] $Noun, [string] $PreferredVersion)
    if (-not $Noun) { return $null }
    $cmdlet = $cmdletMapping["Get-$Noun"]
    if (-not $cmdlet) { return $null }
    $variants = @($cmdlet.Variants | Where-Object { $_.Method -eq 'GET' })
    $lists = @($variants | Where-Object { $_.URI -notmatch '\}$' })
    $chosen = @($lists + $variants)[0]
    if (-not $chosen) { return $null }
    $version = if ($chosen.ApiVersion) { $chosen.ApiVersion } elseif ($cmdlet.ApiVersion) { $cmdlet.ApiVersion } else { $PreferredVersion }
    @{ Path = $chosen.URI; ApiVersion = $version }
}

$graphWorkloads = 'MicrosoftGraph', 'Intune'
$cmdletEndpoints = @{ ExchangeOnline = 'exchange'; SecurityComplianceCenter = 'compliance'; MicrosoftTeams = 'teams'; PnP = 'sharepoint' }
$resolutionOnly = @($overrides.ResolutionOnlyPermissions)

$resources = [System.Collections.Generic.List[object]]::new()
$skipped = [System.Collections.Generic.List[string]]::new()
foreach ($settingsFile in Get-ChildItem -Path $resourceRoot -Filter settings.json -Recurse -File | Sort-Object FullName) {
    $settings = Get-Content -LiteralPath $settingsFile.FullName -Raw | ConvertFrom-Json
    if ($settings.mode -ne 'Configuration') { continue }
    # The folder name, not resourceName: one settings.json (EXOAtpProtectionPolicyRule) still holds a template's placeholder.
    $name = $settingsFile.Directory.Name -replace '^MSFT_', ''
    if ($overrides.SkipResources.ContainsKey($name)) { $skipped.Add("$name ($($overrides.SkipResources[$name]))"); continue }
    $generatedFrom = $settings.generatedFrom
    $cmdlets = @($settings.commands | ForEach-Object { $_.cmdlets })
    $resources.Add([pscustomobject]@{
            Name        = $name
            Workload    = [string]$generatedFrom.workload
            Noun        = [string]$generatedFrom.cmdletNoun
            ApiVersion  = [string]$generatedFrom.apiVersion
            EntityType  = [string]$generatedFrom.entityType
            Cmdlets     = $cmdlets
            Graph       = @(Get-ApplicationReadPermission -Settings $settings -Group 'graph')
            OtherGroups = @(Get-ApplicationReadPermission -Settings $settings -Group ($settings.permissions.PSObject.Properties.Name | Where-Object { $_ -ne 'graph' }))
            Keys        = @(Get-KeyProperty -ModulePath (Join-Path $settingsFile.DirectoryName "MSFT_$name.psm1"))
        })
}

$unknown = @($overrides.Resources.Keys + $overrides.SkipResources.Keys | Where-Object { $_ -notin $resources.Name -and $_ -notin ($skipped -replace ' \(.*$', '') })
if ($unknown) { throw "The overrides name resources Microsoft365DSC does not have as Configuration resources: $($unknown -join ', '). Nothing was written." }

#endregion

#region One source per resource (or several)

function Get-ServiceName {
    param([string] $ResourceName)
    foreach ($rule in $overrides.ServicePrefixes) {
        if ($ResourceName.StartsWith($rule.Prefix, [System.StringComparison]::Ordinal)) { return $rule.Service }
    }
    throw "No service prefix matches $ResourceName. Add one to ServicePrefixes in the overrides file."
}

function Get-ResourceStem {
    param([string] $ResourceName)
    foreach ($prefix in $overrides.StemPrefixes) {
        if ($ResourceName.StartsWith($prefix, [System.StringComparison]::Ordinal) -and $ResourceName.Length -gt $prefix.Length) {
            return $ResourceName.Substring($prefix.Length)
        }
    }
    $ResourceName
}

# A source is a hashtable: Kind, Service, and for graph Path/ApiVersion, for cmdlet Endpoint/Command, for rest Endpoint/Path.
$sources = [System.Collections.Generic.List[object]]::new()
$unmapped = [System.Collections.Generic.List[string]]::new()
foreach ($resource in $resources) {
    $service = Get-ServiceName -ResourceName $resource.Name
    $resourceSources = @()
    if ($overrides.Resources.ContainsKey($resource.Name)) {
        $resourceSources = @($overrides.Resources[$resource.Name] | ForEach-Object { Copy-Hashtable $_ })
    } elseif ($resource.Workload -in $graphWorkloads) {
        $list = Get-GraphListUri -Noun $resource.Noun -PreferredVersion $resource.ApiVersion
        if ($list -and $list.Path -notmatch '\{') { $resourceSources = @([ordered]@{ Kind = 'graph'; Path = $list.Path; ApiVersion = $list.ApiVersion }) }
    } elseif ($cmdletEndpoints.ContainsKey($resource.Workload) -and $resource.Noun -and "Get-$($resource.Noun)" -in $resource.Cmdlets) {
        $resourceSources = @([ordered]@{ Kind = 'cmdlet'; Endpoint = $cmdletEndpoints[$resource.Workload]; Command = "Get-$($resource.Noun)" })
    }
    if (-not $resourceSources) { $unmapped.Add("$($resource.Name) ($($resource.Workload))"); continue }
    foreach ($source in $resourceSources) {
        if (-not $source.Contains('Service')) { $source.Service = $service }
        if ($source.Kind -eq 'graph' -and -not $source.Contains('ApiVersion')) { $source.ApiVersion = 'beta' }
        $source.Resource = $resource
        $sources.Add($source)
    }
}
if ($unmapped) { throw "These Configuration resources have no source. Add them to Resources or SkipResources in the overrides file: $($unmapped -join ', '). Nothing was written." }

# CIPP's extra configuration endpoints. One that a Microsoft365DSC entry already reads only adds cipp to it.
foreach ($extra in $overrides.Extras) {
    $source = Copy-Hashtable $extra
    if ($source.Kind -eq 'graph' -and -not $source.Contains('ApiVersion')) { $source.ApiVersion = 'beta' }
    $source.Resource = $null
    $sources.Add($source)
}

#endregion

#region Group into types

function Get-GroupKey {
    param($Source)
    switch ($Source.Kind) {
        'graph' { "graph:$(ConvertTo-PathKey $Source.Path)" }
        'cmdlet' { "cmdlet:$($Source.Endpoint):$($Source.Command.ToLowerInvariant())" }
        'rest' { "rest:$($Source.Endpoint):$(ConvertTo-PathKey $Source.Path)" }
        default { throw "Unknown source kind '$($Source.Kind)'." }
    }
}

$groups = [ordered]@{}
foreach ($source in $sources) {
    # Group gives a source its own group key, for a second type that reads the same path with another filter.
    $key = if ($source.Contains('MergeInto')) { $source.MergeInto } elseif ($source.Contains('Group')) { $source.Group } else { Get-GroupKey $source }
    if (-not $groups.Contains($key)) { $groups[$key] = [System.Collections.Generic.List[object]]::new() }
    $groups[$key].Add($source)
}

# The Graph paths Maester's checks and helpers read.
$maesterPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($folder in 'powershell/public', 'powershell/internal', 'tests', 'packs') {
    $root = Join-Path $RepositoryRoot $folder
    if (-not (Test-Path -LiteralPath $root)) { continue }
    foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File -Include '*.ps1', '*.psm1') {
        $text = [System.IO.File]::ReadAllText($file.FullName)
        foreach ($match in [regex]::Matches($text, '-RelativeUri\s+[''"]([^''"$]+)')) {
            $null = $maesterPaths.Add((ConvertTo-PathKey ($match.Groups[1].Value -replace '`', '' -replace '^/?(beta|v1\.0)/', '')))
        }
    }
}
$entraExporterPaths = [System.Collections.Generic.HashSet[string]]::new([string[]]@($overrides.EntraExporterPaths | ForEach-Object { ConvertTo-PathKey $_ }), [System.StringComparer]::OrdinalIgnoreCase)
$cippPaths = [System.Collections.Generic.HashSet[string]]::new([string[]]@($overrides.CippPaths | ForEach-Object { ConvertTo-PathKey $_ }), [System.StringComparer]::OrdinalIgnoreCase)

function Merge-Child {
    # Adds children by property name; the first definition of a property wins.
    param($List, $Children)
    foreach ($child in @($Children)) {
        if (-not $child) { continue }
        if (@($List | Where-Object { $_.property -eq $child.property })) { continue }
        $List.Add($child)
    }
}

function ConvertTo-SortedQuery {
    # A query hashtable with its parameters in ordinal order, so a regenerated file does not change with hash order.
    param($Query)
    if ($null -eq $Query) { return $null }
    $sorted = [ordered]@{}
    foreach ($name in @($Query.Keys | Sort-Object -Culture 'en-US' -CaseSensitive)) { $sorted[$name] = $Query[$name] }
    $sorted
}

function New-Child {
    param([System.Collections.IDictionary] $Definition, $DefaultVersion)
    $child = [ordered]@{
        property     = $Definition.Property
        path         = $Definition.Path
        apiVersion   = if ($Definition.Contains('ApiVersion')) { $Definition.ApiVersion } else { $DefaultVersion }
        select       = if ($Definition.Contains('Select')) { , @($Definition.Select) } else { $null }
        expand       = if ($Definition.Contains('Expand')) { , @($Definition.Expand) } else { $null }
        single       = [bool]$Definition.Single
        ids          = [bool]$Definition.Ids
        ignoreErrors = if ($Definition.Contains('IgnoreErrors')) { , @($Definition.IgnoreErrors) } else { , @() }
    }
    if ($Definition.Contains('Query')) { $child.query = ConvertTo-SortedQuery $Definition.Query }
    # Opt-in, so the other children stay as they are: the page size of a large relationship (a group's members).
    if ($Definition.Contains('Top')) { $child.top = [int]$Definition.Top }
    $child
}

$entries = [System.Collections.Generic.List[object]]::new()
$unnamed = [System.Collections.Generic.List[string]]::new()
# The cmdlet entries Backup-MtTenant reads over REST: the ones checked against a tenant (EnabledCmdletTypes).
$enabledCmdletTypes = [System.Collections.Generic.HashSet[string]]::new([string[]]@($overrides.EnabledCmdletTypes | Where-Object { $_ }), [System.StringComparer]::Ordinal)
foreach ($groupKey in $groups.Keys) {
    $members = $groups[$groupKey]
    $primary = @($members | Where-Object { -not $_.Contains('MergeInto') })[0]
    if (-not $primary) { throw "$groupKey has only MergeInto sources." }
    $type = if ($overrides.Types.ContainsKey($groupKey)) { Copy-Hashtable $overrides.Types[$groupKey] } else { [ordered]@{} }
    # An extra source (no Microsoft365DSC resource) can carry its type's facts itself; a Types entry still wins.
    if (-not $primary.Resource) {
        foreach ($property in 'Expand', 'Headers', 'Tier', 'Category', 'CloudOnly', 'Delta', 'Enabled', 'Notes', 'Volatile', 'Restore', 'References', 'NoAssignments', 'Assignments') {
            if (-not $type.Contains($property) -and $primary.Contains($property)) { $type[$property] = Copy-Hashtable $primary[$property] }
        }
    }
    $resourcesInGroup = @($members | Where-Object { $_.Resource } | ForEach-Object { $_.Resource } | Sort-Object Name -Unique)

    # Name: the type override, the source's own Name, or the resource's name without its prefix.
    $ownResources = @($members | Where-Object { $_.Resource -and -not $_.Contains('MergeInto') } | ForEach-Object { $_.Resource.Name } | Sort-Object -Unique)
    $name = if ($type.Contains('Name')) { $type.Name } elseif ($primary.Contains('Name')) { $primary.Name } elseif ($ownResources.Count -eq 1) {
        ConvertTo-KebabCase (Get-ResourceStem $ownResources[0])
    } else { $unnamed.Add("$groupKey ($($resourcesInGroup.Name -join ', '))"); continue }
    $service = if ($type.Contains('Service')) { $type.Service } else { $primary.Service }
    $kebabFormat = '^[a-z0-9]+(-[a-z0-9]+)*$'
    if ($name -cnotmatch $kebabFormat) { throw "The type name '$name' for $groupKey is not lowercase kebab-case." }

    $singleton = if ($type.Contains('Singleton')) { [bool]$type.Singleton } elseif ($primary.Contains('Singleton')) { [bool]$primary.Singleton } else {
        $resourcesInGroup.Count -eq 1 -and $resourcesInGroup[0].Keys -contains 'IsSingleInstance' -and -not $type.Contains('Key')
    }

    switch ($primary.Kind) {
        'graph' {
            $source = [ordered]@{
                kind       = 'graph'
                apiVersion = if (@($members | Where-Object { $_.Contains('ApiVersion') } | ForEach-Object { $_.ApiVersion }) -contains 'beta') { 'beta' } else { 'v1.0' }
                path       = $primary.Path
                singleton  = $singleton
                select     = if ($type.Contains('Select')) { , @($type.Select) } elseif ($primary.Contains('Select')) { , @($primary.Select) } else { $null }
                expand     = if ($type.Contains('Expand')) { , @($type.Expand) } else { $null }
                filter     = if ($type.Contains('Filter')) { $type.Filter } elseif ($primary.Contains('Filter')) { $primary.Filter } else { $null }
                headers    = if ($type.Contains('Headers')) { $type.Headers } else { $null }
            }
            if ($type.Contains('ApiVersion')) { $source.apiVersion = $type.ApiVersion }
            # Opt-in, so the other entries stay as they are: keys, for an API with no list operation (each object is read
            # as path/{key}; the override says KeyList, since a hashtable key named Keys hides the hashtable's own Keys),
            # ignoreErrors, the errors of the source's own read that mean nothing is configured, and notLicensedErrors,
            # the errors of that read that mean the tenant has no licence for the feature.
            foreach ($pair in @(@('KeyList', 'keys'), @('IgnoreErrors', 'ignoreErrors'), @('NotLicensedErrors', 'notLicensedErrors'))) {
                $values = if ($type.Contains($pair[0])) { @($type[$pair[0]]) } elseif ($primary.Contains($pair[0])) { @($primary[$pair[0]]) } else { @() }
                if ($values) { $source[$pair[1]] = [string[]] $values }
            }
            # Opt-in too: readEach, for an API whose list leaves out part of each object (a lifecycle workflow's tasks and
            # executionConditions): each object the list returns is read again as path/{key}.
            $readEach = if ($type.Contains('ReadEach')) { $type.ReadEach } elseif ($primary.Contains('ReadEach')) { $primary.ReadEach } else { $null }
            if ($readEach) { $source.readEach = $true }
            # Opt-in too: the page size of a large list ($top), for the directory tier.
            $top = if ($type.Contains('Top')) { $type.Top } elseif ($primary.Contains('Top')) { $primary.Top } else { $null }
            if ($top) { $source.top = [int]$top }
            # Opt-in too: how -CloudUsersAndGroupsOnly leaves out the objects synced from on-premises AD (a filter Graph
            # applies, or a property read after the read).
            if ($type.Contains('CloudOnly')) {
                $cloudOnly = [ordered]@{}
                foreach ($cloudKey in @($type.CloudOnly.Keys | Sort-Object)) { $cloudOnly[$cloudKey] = [string]$type.CloudOnly[$cloudKey] }
                $source.cloudOnly = $cloudOnly
            }
            # Opt-in too: a Graph delta query on path/delta. select: the relationships it adds to $select (members, owners,
            # manager), whose changes it tracks; the children with those names are read from it, not one read per object.
            # incremental: a run can read only the changes since the last one, from the delta link kept in the manifest.
            if ($type.Contains('Delta')) {
                $delta = [ordered]@{ select = [string[]]@($type.Delta.Select) }
                if ($type.Delta.Contains('Incremental')) { $delta.incremental = [bool]$type.Delta.Incremental }
                $source.delta = $delta
            }
            $defaultKey = 'id'; $defaultName = 'displayName'
        }
        'cmdlet' {
            $source = [ordered]@{
                kind       = 'cmdlet'
                endpoint   = $primary.Endpoint
                command    = $primary.Command
                singleton  = $singleton
                parameters = if ($type.Contains('Parameters')) { $type.Parameters } elseif ($primary.Contains('Parameters')) { $primary.Parameters } else { $null }
            }
            # The resource's key property, where it is obviously also a property of the cmdlet's output.
            $obvious = if ($primary.Endpoint -eq 'sharepoint') { 'Identity', 'Name', 'Title', 'Key' } else { 'Identity', 'Name' }
            $resourceKey = @($resourcesInGroup | ForEach-Object { $_.Keys | Select-Object -First 1 } | Where-Object { $_ -in $obvious })[0]
            $defaultKey = if ($resourceKey) { $resourceKey } else { 'Identity' }
            # Opt-in, like a Graph source: the errors of the cmdlet that mean nothing is configured.
            $values = if ($type.Contains('IgnoreErrors')) { @($type.IgnoreErrors) } elseif ($primary.Contains('IgnoreErrors')) { @($primary.IgnoreErrors) } else { @() }
            if ($values) { $source.ignoreErrors = [string[]] $values }
            $defaultName = if ($primary.Endpoint -eq 'teams') { 'Identity' } elseif ($defaultKey -eq 'Identity') { 'Name' } else { $defaultKey }
        }
        'rest' {
            $source = [ordered]@{
                kind      = 'rest'
                endpoint  = $primary.Endpoint
                path      = $primary.Path
                singleton = $singleton
                query     = ConvertTo-SortedQuery $(if ($type.Contains('Query')) { $type.Query } elseif ($primary.Contains('Query')) { $primary.Query } else { $null })
            }
            # Opt-in, so the other entries stay as they are: a POST list (Method), the property of the answer that holds
            # the rows (List), the Azure scopes {scope} is read at (Scope) and the errors that mean nothing is configured.
            foreach ($pair in @(@('Method', 'method'), @('List', 'list'))) {
                $value = if ($type.Contains($pair[0])) { $type[$pair[0]] } elseif ($primary.Contains($pair[0])) { $primary[$pair[0]] } else { $null }
                if ($value) { $source[$pair[1]] = [string]$value }
            }
            foreach ($pair in @(@('Scope', 'scope'), @('IgnoreErrors', 'ignoreErrors'))) {
                $values = if ($type.Contains($pair[0])) { @($type[$pair[0]]) } elseif ($primary.Contains($pair[0])) { @($primary[$pair[0]]) } else { @() }
                if ($values) { $source[$pair[1]] = [string[]] $values }
            }
            $defaultKey = 'id'; $defaultName = 'name'
        }
    }
    if ($singleton) { $defaultKey = ''; $defaultName = '' }
    $keyProperty = if ($type.Contains('Key')) { $type.Key } elseif ($primary.Contains('Key')) { $primary.Key } else { $defaultKey }
    $nameProperty = if ($type.Contains('NameProperty')) { $type.NameProperty } elseif ($primary.Contains('NameProperty')) { $primary.NameProperty } else { $defaultName }

    # Children: from the type override, from every source in the group, and an Intune assignments navigation.
    $children = [System.Collections.Generic.List[object]]::new()
    $childVersion = if ($primary.Kind -eq 'graph') { $source.apiVersion } else { $null }
    foreach ($definition in @($type.Children) + @($members | Where-Object { $_.Contains('Children') } | ForEach-Object { $_.Children })) {
        if ($definition) { Merge-Child -List $children -Children (New-Child -Definition $definition -DefaultVersion $childVersion) }
    }
    if ($primary.Kind -eq 'graph' -and -not $singleton -and -not $type.NoAssignments) {
        $assignments = "$($primary.Path)/{id}/assignments"
        if ($graphGetUris.Contains($assignments) -or $type.Assignments) {
            Merge-Child -List $children -Children (New-Child -Definition @{ Property = 'assignments'; Path = $assignments } -DefaultVersion $childVersion)
        }
    }
    $references = [System.Collections.Generic.List[string]]::new()
    foreach ($reference in @($type.References)) { if ($reference) { $references.Add($reference) } }
    if (@($children | Where-Object { $_.property -eq 'assignments' }) -and $primary.Kind -eq 'graph') {
        $references.Add('$.assignments[*].target.groupId')
    }

    # Permissions: the union of the resources' application read permissions, without the ones Microsoft365DSC
    # only needs to turn ids into names, unless nothing else is left.
    $permissions = if ($type.Contains('Permissions')) { @($type.Permissions) } elseif ($primary.Contains('Permissions')) { @($primary.Permissions) } else {
        $all = @(foreach ($resource in $resourcesInGroup) { if ($primary.Kind -eq 'graph') { $resource.Graph } else { $resource.OtherGroups } }) | Where-Object { $_ } | Sort-Object -Unique
        # A backup only reads: ReadWrite permissions some resources list for reading are left out too.
        $kept = @($all | Where-Object { $_ -notin $resolutionOnly -and $_ -notmatch '\.ReadWrite\.' })
        if ($kept) { $kept } else { $all }
    }
    # 'User' is how Microsoft365DSC says a signed-in user's own access is enough, not a permission.
    $permissions = @($permissions | Where-Object { $_ -and $_ -cne 'User' } | Sort-Object -Unique -Culture 'en-US')

    # Volatile and redacted properties.
    $volatile = [System.Collections.Generic.List[string]]::new()
    foreach ($property in @($overrides.Volatile[$primary.Kind]) + @($type.Volatile)) { if ($property -and -not $volatile.Contains($property)) { $volatile.Add($property) } }
    $redact = @(@($type.Redact) + @($members | Where-Object { $_.Contains('Redact') } | ForEach-Object { $_.Redact }) | Where-Object { $_ } | Sort-Object -Unique)

    # Restore hints. Graph: POST to the collection and PATCH the item, or PATCH a singleton; a cmdlet: its New- and Set- cmdlets.
    $restore = [ordered]@{ docs = $null; create = $null; update = $null; notes = '' }
    if ($primary.Kind -eq 'graph') {
        $entityTypes = @($resourcesInGroup | Where-Object { $_.Workload -eq 'MicrosoftGraph' -and $_.EntityType } | ForEach-Object { $_.EntityType } | Sort-Object -Unique)
        if ($entityTypes.Count -eq 1) {
            $view = if ($source.apiVersion -eq 'beta') { '?view=graph-rest-beta' } else { '' }
            $restore.docs = "https://learn.microsoft.com/graph/api/resources/$($entityTypes[0].ToLowerInvariant())$view"
        }
        if ($singleton) {
            $restore.update = [ordered]@{ method = 'PATCH'; path = $primary.Path }
        } elseif ($primary.Path -notmatch '/microsoft\.graph\.') {
            $restore.create = [ordered]@{ method = 'POST'; path = $primary.Path }
            $restore.update = [ordered]@{ method = 'PATCH'; path = "$($primary.Path)/{id}" }
        }
    } elseif ($primary.Kind -eq 'cmdlet') {
        $noun = $primary.Command.Substring(4)
        $allCmdlets = @($resourcesInGroup | ForEach-Object { $_.Cmdlets })
        $new = @($allCmdlets | Where-Object { $_ -eq "New-$noun" })[0]
        $set = @($allCmdlets | Where-Object { $_ -eq "Set-$noun" })[0]
        if ($new) { $restore.create = [ordered]@{ command = "New-$noun" } }
        if ($set) { $restore.update = [ordered]@{ command = "Set-$noun" } }
        $docsCmdlet = if ($set) { "Set-$noun" } else { $primary.Command }
        $restore.docs = switch ($primary.Endpoint) {
            { $_ -in 'exchange', 'compliance' } { "https://learn.microsoft.com/powershell/module/exchange/$($docsCmdlet.ToLowerInvariant())" }
            'teams' { "https://learn.microsoft.com/powershell/module/teams/$($docsCmdlet.ToLowerInvariant())" }
            'sharepoint' { "https://pnp.github.io/powershell/cmdlets/$docsCmdlet.html" }
            default { $null }
        }
    }
    if ($type.Contains('Restore')) { foreach ($k in $type.Restore.Keys) { $restore[$k] = Copy-Hashtable $type.Restore[$k] } }
    if ($restore.update -and $restore.update.Contains('path') -and $keyProperty -and $keyProperty -ne 'id') {
        $restore.update.path = $restore.update.path -replace '\{id\}$', "{$keyProperty}"
    }

    # Where the shape was learned.
    $learnedFrom = [System.Collections.Generic.List[string]]::new()
    # An extra source can name the Microsoft365DSC Data resources (users, groups, apps) whose objects it reads: the
    # resources that are not Configuration resources, so they are not read above.
    $m365DscData = @(@($type.M365Dsc) + @($members | Where-Object { $_.Contains('M365Dsc') } | ForEach-Object { $_.M365Dsc }) | Where-Object { $_ } | Sort-Object -Unique)
    if ($resourcesInGroup -or $m365DscData) { $learnedFrom.Add('m365dsc') }
    # A source with its own Group reads a path another type reads too, with another filter: what other projects read on
    # that path says nothing about it, so its path is not matched.
    $pathKey = if ($primary.Kind -eq 'graph' -and -not $primary.Contains('Group')) { ConvertTo-PathKey $primary.Path } else { $null }
    if ($pathKey -and $entraExporterPaths.Contains($pathKey) -or $type.EntraExporter -or @($members | Where-Object { $_.Contains('EntraExporter') })) { $learnedFrom.Add('entraexporter') }
    if (@($members | Where-Object { $_.Contains('Cipp') }) -or ($pathKey -and $cippPaths.Contains($pathKey))) { $learnedFrom.Add('cipp') }
    # Maester's checks: a path they read with -RelativeUri, or a source that says so (read through a helper).
    if (($pathKey -and $maesterPaths.Contains($pathKey)) -or $type.Maester -or @($members | Where-Object { $_.Contains('Maester') })) { $learnedFrom.Add('maester') }
    # The Zero Trust Assessment's checks (graph-reads-inventory: endpoints they read that the catalogue lacked).
    if ($type.Zta -or @($members | Where-Object { $_.Contains('Zta') })) { $learnedFrom.Add('zta') }
    # Microsoft's own API reference (learn.microsoft.com), for an endpoint no other project reads.
    if ($type.Learn -or @($members | Where-Object { $_.Contains('Learn') })) { $learnedFrom.Add('learn') }

    $entry = [ordered]@{
        '$schema'   = '../../catalogue.schema.json'
        type        = "$service/$name"
        displayName = if ($type.Contains('DisplayName')) { $type.DisplayName } elseif ($primary.Contains('DisplayName')) { $primary.DisplayName } else { ConvertTo-DisplayName $name }
        service     = $service
        tier        = if ($type.Contains('Tier')) { [string]$type.Tier } else { 'config' }
        source      = $source
        key         = $keyProperty
        name        = $nameProperty
        children    = @($children)
        volatile    = @($volatile)
        redact      = $redact
        references  = @($references)
        permissions = $permissions
        restore     = $restore
        enabled     = if ($type.Contains('Enabled')) { [bool]$type.Enabled } elseif ($primary.Kind -eq 'cmdlet') { $enabledCmdletTypes.Contains("$service/$name") } else { $primary.Kind -eq 'graph' }
        m365dsc     = @(@($resourcesInGroup.Name) + @($m365DscData) | Where-Object { $_ } | Sort-Object -Unique -Culture 'en-US')
        learnedFrom = @($learnedFrom)
    }
    if ($type.Contains('Notes')) { $entry.restore.notes = $type.Notes }
    # The large data set a directory-tier entry belongs to: the name Backup-MtTenant -Type accepts for it (Users,
    # Groups...). Config names the config tier, so it is not a category of its own.
    if ($entry.tier -eq 'directory') {
        if (-not $type.Contains('Category')) { throw "$($entry.type) is a directory-tier type: give it a Category (Users, Groups...) in the overrides file." }
        if ($type.Category -cnotmatch '^[A-Z][A-Za-z0-9]*$' -or $type.Category -eq 'Config') { throw "The Category '$($type.Category)' of $($entry.type) is not a PascalCase name other than Config." }
        $entry.Insert(5, 'category', [string]$type.Category)
    } elseif ($type.Contains('Category')) {
        throw "$($entry.type) is a config-tier type, which the Config category holds: only a directory-tier type has a Category."
    }
    $entries.Add($entry)
}

if ($unnamed) { throw "These endpoints are read by several resources. Give each a Name in Types in the overrides file: $($unnamed -join '; '). Nothing was written." }
$duplicates = @($entries | Group-Object { $_.type } | Where-Object Count -GT 1 | ForEach-Object Name)
if ($duplicates) { throw "These types repeat: $($duplicates -join ', '). Give the groups different Names in the overrides file. Nothing was written." }
$unusedTypes = @($overrides.Types.Keys | Where-Object { -not $groups.Contains($_) })
$unknownCmdletTypes = @($enabledCmdletTypes | Where-Object { $_ -cnotin @($entries | Where-Object { $_.source.kind -eq 'cmdlet' } | ForEach-Object { $_.type }) })
if ($unknownCmdletTypes) { throw "EnabledCmdletTypes names types that are not cmdlet entries: $($unknownCmdletTypes -join ', '). Nothing was written." }
if ($unusedTypes) { throw "The overrides describe types no source reads: $($unusedTypes -join ', '). Nothing was written." }

#endregion

#region Write

$null = New-Item -Path $OutputPath -ItemType Directory -Force
$OutputPath = (Resolve-Path -LiteralPath $OutputPath).Path
Get-ChildItem -LiteralPath $OutputPath -Recurse -File -Filter '*.json' | Remove-Item -Force
Get-ChildItem -LiteralPath $OutputPath -Recurse -Directory | Sort-Object { $_.FullName.Length } -Descending |
    Where-Object { -not (Get-ChildItem -LiteralPath $_.FullName -Force) } | Remove-Item -Force

$utf8 = [System.Text.UTF8Encoding]::new($false)
foreach ($entry in $entries | Sort-Object { $_.type } -Culture 'en-US') {
    $service, $name = $entry.type.Split('/')
    $folder = Join-Path $OutputPath $service
    $null = New-Item -Path $folder -ItemType Directory -Force
    # ConvertTo-Json writes the platform's line endings and 2-space indent; the catalogue uses LF everywhere.
    $json = ($entry | ConvertTo-Json -Depth 20) -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText((Join-Path $folder "$name.json"), "$json`n", $utf8)
}

$byService = $entries | Group-Object { $_.service } | Sort-Object Name | ForEach-Object { "$($_.Name) $($_.Count)" }
Write-Host "Wrote $($entries.Count) catalogue entries to $OutputPath ($(@($entries | Where-Object { $_.enabled }).Count) enabled): $($byService -join ', ')"
Write-Host "Covered $($resources.Count) Microsoft365DSC Configuration resources; skipped $($skipped.Count): $($skipped -join '; ')"

#endregion
