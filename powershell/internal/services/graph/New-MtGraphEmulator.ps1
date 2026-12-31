function New-MtGraphEmulator {
    <#
    .SYNOPSIS
    Internal: Builds the in-memory tenant of Graph emulation from a scenario's live.json.

    .DESCRIPTION
    The emulated tenant (Maester.Engine.Backup.Restore.MtGraphEmulator) knows every type of the backup catalogue at
    its Graph path, with its members and owners, and the recycle-bin paths of the restore recipes. live.json seeds it:

      {
        "objects": [ { "type": "entra/group", "key": "<id>", "object": { ... } } ],
        "deleted": [ { "type": "entra/group", "key": "<id>", "object": { ... } } ],
        "faults":  [ { "method": "PATCH", "path": "^/groups/", "status": 429, "times": 1 } ]
      }

    Exchange Online and Security & Compliance types are answered as cmdlets (CMDLET /<endpoint>/<verb>-<noun>, the
    parameters as the body), keyed by the catalogue's key property.

    objects are in the tenant, deleted ones in its recycle bin, and faults answer the requests they match (method,
    and a regular expression over the path without API version or query) with an error status instead.

    .EXAMPLE
    $emulator = New-MtGraphEmulator -Path ./scenario/live.json
    $emulator.Handle('GET', 'v1.0/groups', $null)

    Lists the groups of the emulated tenant.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an object in memory, changes no state.')]
    [OutputType([object])]
    param(
        # The live.json file that seeds the tenant.
        [Parameter(Mandatory)]
        [string] $Path,

        # The folder of the restore recipes. Defaults to the recipes that ship with the module.
        [Parameter()]
        [string] $RecipePath
    )

    $live = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -Depth 50
    $recipes = Get-MtRestoreRecipe -RecipePath $RecipePath
    $emulator = [Maester.Engine.Backup.Restore.MtGraphEmulator]::new()
    foreach ($entry in @(Get-MtBackupCatalogue)) {
        if ($entry.source.kind -eq 'cmdlet' -and $entry.source.endpoint -in 'exchange', 'compliance', 'teams', 'sharepoint' -and $entry.source.command -match '^Get-(?<noun>[A-Za-z0-9]+)$') {
            # Exchange and Security & Compliance types: their cmdlets are answered at CMDLET /<endpoint>/<verb>-<noun>.
            $type = [Maester.Engine.Backup.Restore.MtGraphEmulatorType]::new()
            $type.Type = [string]$entry.type
            $type.Path = "/cmdlet/$($entry.type)"
            $type.Singleton = [bool]$entry.source.singleton
            $type.CmdletNoun = $Matches.noun
            $type.Endpoint = [string]$entry.source.endpoint
            if ($entry.key) { $type.KeyProperty = [string]$entry.key }
            if ($entry.name) { $type.NameProperty = [string]$entry.name }
            $type.Writable = $recipes.ContainsKey($type.Type)
            if ($type.Writable -and $recipes[$type.Type].State) { $type.State = $recipes[$type.Type].State }
            if ($type.Writable -and $recipes[$type.Type].IdentityParameter) { $type.IdentityParameter = [string]$recipes[$type.Type].IdentityParameter }
            $emulator.AddType($type)
            continue
        }
        if ($entry.source.kind -ne 'graph' -or -not $entry.source.path) { continue }
        $type = [Maester.Engine.Backup.Restore.MtGraphEmulatorType]::new()
        $type.Type = [string]$entry.type
        $type.Path = [string]$entry.source.path
        $type.Singleton = [bool]$entry.source.singleton
        foreach ($child in @($entry.children | Where-Object { $_ })) {
            if ($child.ids) { $type.Children[[string]$child.property] = [string]$child.path } else { $type.ObjectChildren[[string]$child.property] = [string]$child.path }
        }
        $recipe = if ($recipes.ContainsKey($type.Type)) { $recipes[$type.Type] } else { $null }
        if ($recipe) {
            $type.Writable = $true
            # A singleton that the recipe writes at another path than the catalogue reads (the authorization policy).
            if ($type.Singleton -and $recipe.ItemPath -and $recipe.ItemPath -ne $type.Path) { $type.Aliases = [string[]]@($recipe.ItemPath) }
            foreach ($collection in @($recipe.Collections)) {
                $type.Collections[[string]$collection.Path] = [string[]]@([string]$collection.Property, [string]$collection.BodyProperty)
            }
            if ($recipe.CreatePath) { $type.CreatePath = $recipe.CreatePath }
            if ($recipe.Remove) { $type.RemovePath = $recipe.Remove.Path }
            if ($recipe.Undelete) {
                $type.DeletedPath = $recipe.Undelete.GetPath
                $type.RestorePath = $recipe.Undelete.RestorePath
            }
        }
        $emulator.AddType($type)
    }

    foreach ($set in @(@{ Items = $live.objects; Deleted = $false }, @{ Items = $live.deleted; Deleted = $true })) {
        foreach ($item in @($set.Items | Where-Object { $_ })) {
            $emulator.Seed([string]$item.type, [string]$item.key, ($item.object | ConvertTo-Json -Depth 50 -Compress), $set.Deleted)
        }
    }
    foreach ($item in @($live.faults | Where-Object { $_ })) {
        $fault = [Maester.Engine.Backup.Restore.MtGraphEmulatorFault]::new()
        if ($item.method) { $fault.Method = [string]$item.method }
        if ($item.path) { $fault.Path = [string]$item.path }
        if ($item.status) { $fault.Status = [int]$item.status }
        if ($item.body) { $fault.Body = if ($item.body -is [string]) { $item.body } else { $item.body | ConvertTo-Json -Depth 20 -Compress } }
        if ($null -ne $item.times) { $fault.Times = [int]$item.times }
        $emulator.AddFault($fault)
    }
    return $emulator
}
