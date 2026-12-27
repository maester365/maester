function Get-MtRestoreRecipe {
    <#
    .SYNOPSIS
    Internal: Loads the restore recipes that ship with the module, by catalogue type.

    .DESCRIPTION
    A restore recipe (assets/backup/restore/<service>/<type>/recipe.json) says how objects of one catalogue type are
    written back: the paths, the write permissions, the properties Graph sets itself, the types an object depends on
    and how a deleted object is brought back. The engine (MtRestoreRecipe.LoadFolder) reads and checks them.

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
    if (-not $RecipePath) {
        $RecipePath = Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/backup/restore'
    }
    return [Maester.Engine.Backup.Restore.MtRestoreRecipe]::LoadFolder($RecipePath)
}
