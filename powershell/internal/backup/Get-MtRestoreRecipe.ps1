function Get-MtRestoreRecipe {
    <#
    .SYNOPSIS
    Internal: Loads the restore recipes that ship with the module, by catalogue type.

    .DESCRIPTION
    A restore recipe (assets/backup/restore/<service>/<type>/recipe.json) says how objects of one catalogue type are
    written back: the paths, the write permissions, the properties Graph sets itself, the types an object depends on
    and how a deleted object is brought back. The engine (MtRestoreRecipe.LoadFolder) reads and checks them.

    Recipes you are writing (New-MtRestoreRecipe) are loaded too from the folders in the MAESTER_RESTORE_RECIPE_PATH
    environment variable, separated like PATH. A recipe there replaces the shipped recipe for the same type, with a
    warning.

    .EXAMPLE
    $recipes = Get-MtRestoreRecipe
    $recipes['entra/conditional-access-policy'].Permissions

    Returns the permissions that restoring a Conditional Access policy needs.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        # The folder of the recipes. Defaults to the recipes that ship with the module; used by Maester's tests.
        [Parameter()]
        [string] $RecipePath
    )

    Assert-MtBackupEngine
    if ($RecipePath) { return [Maester.Engine.Backup.Restore.MtRestoreRecipe]::LoadFolder($RecipePath) }

    $recipes = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::LoadFolder((Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/backup/restore'))
    $extra = [string]$env:MAESTER_RESTORE_RECIPE_PATH
    foreach ($folder in @($extra.Split([System.IO.Path]::PathSeparator) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        if (-not (Test-Path -LiteralPath $folder -PathType Container)) {
            Write-Warning "MAESTER_RESTORE_RECIPE_PATH names a folder that does not exist: $folder"
            continue
        }
        $local = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::LoadFolder((Resolve-Path -LiteralPath $folder).ProviderPath)
        foreach ($type in $local.Keys) {
            if ($recipes.ContainsKey($type)) { Write-Warning "Using your restore recipe for $type from $folder instead of the one that ships with Maester." }
            $recipes[$type] = $local[$type]
        }
    }
    return $recipes
}
