# New-MtRestoreRecipe: the draft recipe it writes from the catalogue, and how the restore commands load recipes from
# MAESTER_RESTORE_RECIPE_PATH.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
}

Describe 'New-MtRestoreRecipe' {
    BeforeEach {
        $script:Folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))
    }

    It 'writes a recipe the engine accepts, from the catalogue entry' {
        $file = New-MtRestoreRecipe -Type entra/administrative-unit -Path $script:Folder -InformationAction SilentlyContinue
        $file.FullName | Should -Be (Join-Path -Path $script:Folder -ChildPath 'entra/administrative-unit/recipe.json')
        $json = Get-Content -LiteralPath $file.FullName -Raw
        $recipe = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse($json)
        $recipe.ListPath | Should -Be '/directory/administrativeUnits'
        $recipe.ItemPath | Should -Be '/directory/administrativeUnits/{id}'
        $recipe.Operations | Should -Be @('update', 'create')
        $recipe.ReadOnly | Should -Contain 'id'
        $recipe.Permissions | Should -Contain 'AdministrativeUnit.ReadWrite.All'
        $recipe.Eval.RenderCreate('MaesterRestoreEval-x') | Should -Match '"displayName":"MaesterRestoreEval-x"'
    }

    It 'writes a singleton without create or an eval section' {
        $file = New-MtRestoreRecipe -Type entra/authorization-policy -Path $script:Folder -InformationAction SilentlyContinue -WarningAction SilentlyContinue
        $recipe = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse((Get-Content -LiteralPath $file.FullName -Raw))
        $recipe.Singleton | Should -BeTrue
        $recipe.Operations | Should -Be @('update')
        $recipe.Eval | Should -BeNullOrEmpty
    }

    It 'warns when Maester already has a recipe for the type' {
        $null = New-MtRestoreRecipe -Type entra/group -Path $script:Folder -InformationAction SilentlyContinue -WarningVariable warnings -WarningAction SilentlyContinue
        "$warnings" | Should -Match 'already has a restore recipe for entra/group'
    }

    It 'refuses a type the catalogue does not have' {
        { New-MtRestoreRecipe -Type entra/no-such-type -Path $script:Folder } | Should -Throw '*has no type*'
    }

    It 'does not replace a recipe without -Force' {
        $null = New-MtRestoreRecipe -Type entra/administrative-unit -Path $script:Folder -InformationAction SilentlyContinue
        { New-MtRestoreRecipe -Type entra/administrative-unit -Path $script:Folder -InformationAction SilentlyContinue } | Should -Throw '*-Force*'
        { New-MtRestoreRecipe -Type entra/administrative-unit -Path $script:Folder -Force -InformationAction SilentlyContinue } | Should -Not -Throw
    }

    It 'writes nothing with -WhatIf' {
        $null = New-MtRestoreRecipe -Type entra/administrative-unit -Path $script:Folder -WhatIf
        Test-Path -LiteralPath $script:Folder | Should -BeFalse
    }
}

Describe 'Restore recipes from MAESTER_RESTORE_RECIPE_PATH' {
    BeforeAll {
        $script:Saved = $env:MAESTER_RESTORE_RECIPE_PATH
        $script:Local = Join-Path -Path $TestDrive -ChildPath 'local-recipes'
        $null = New-MtRestoreRecipe -Type entra/administrative-unit -Path $script:Local -InformationAction SilentlyContinue
        $null = New-MtRestoreRecipe -Type entra/group -Path $script:Local -InformationAction SilentlyContinue -WarningAction SilentlyContinue
    }

    AfterAll {
        $env:MAESTER_RESTORE_RECIPE_PATH = $script:Saved
    }

    It 'adds the recipes in the folders it names, and a local recipe replaces the shipped one with a warning' {
        $env:MAESTER_RESTORE_RECIPE_PATH = (@($script:Local, (Join-Path -Path $TestDrive -ChildPath 'missing')) -join [System.IO.Path]::PathSeparator)
        $result = InModuleScope Maester {
            $recipes = Get-MtRestoreRecipe -WarningVariable w -WarningAction SilentlyContinue
            [pscustomobject]@{ Recipes = $recipes; Warnings = "$w" }
        }
        $result.Recipes.ContainsKey('entra/administrative-unit') | Should -BeTrue
        $result.Recipes.ContainsKey('entra/conditional-access-policy') | Should -BeTrue
        $result.Recipes['entra/group'].Notes | Should -Match 'Draft written by New-MtRestoreRecipe'
        $result.Warnings | Should -Match 'Using your restore recipe for entra/group'
        $result.Warnings | Should -Match 'does not exist'
    }

    It 'loads only the shipped recipes when it is not set' {
        $env:MAESTER_RESTORE_RECIPE_PATH = $null
        $recipes = InModuleScope Maester { Get-MtRestoreRecipe }
        $recipes.ContainsKey('entra/administrative-unit') | Should -BeFalse
    }
}
