function Get-MtRestoreRecipePermission {
    <#
    .SYNOPSIS
    Internal: Returns the Microsoft Graph permissions of every restore recipe, sorted and without duplicates.

    .DESCRIPTION
    Used by Get-MtGraphScope -Restore (and so Connect-Maester -Restore and New-MtMaesterApp -Restore). These include
    write permissions, which is why they are never part of the default scopes.

    .EXAMPLE
    Get-MtRestoreRecipePermission

    Returns Group.ReadWrite.All, Policy.ReadWrite.ConditionalAccess and the other permissions restores need.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    $recipes = Get-MtRestoreRecipe
    return [string[]]@($recipes.Values | ForEach-Object { $_.Permissions } | Where-Object { $_ } | Sort-Object -Unique)
}
