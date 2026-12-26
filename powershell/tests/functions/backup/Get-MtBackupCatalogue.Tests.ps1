BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:CataloguePath = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue").Path
}

Describe 'Get-MtBackupCatalogue' {
    It 'lists every entry of the catalogue, sorted by type' {
        $entries = @(Get-MtBackupCatalogue -CataloguePath $script:CataloguePath)
        @($entries.type) | Should -Be @('entra/authorization-policy', 'entra/conditional-access-policy', 'entra/group', 'entra/named-location', 'intune/device-configuration')
        $entries[0].PSObject.TypeNames[0] | Should -Be 'Maester.BackupCatalogueEntry'
        $entries[0].source.singleton | Should -BeTrue
        $entries[2].tier | Should -Be 'directory'
        $entries[4].children[0].property | Should -Be 'assignments'
    }

    It 'filters by service and by type, with wildcards' {
        @(Get-MtBackupCatalogue -CataloguePath $script:CataloguePath -Service intune).type | Should -Be @('intune/device-configuration')
        @(Get-MtBackupCatalogue -CataloguePath $script:CataloguePath -Type 'entra/*-policy').type | Should -Be @('entra/authorization-policy', 'entra/conditional-access-policy')
        @(Get-MtBackupCatalogue -CataloguePath $script:CataloguePath -Service entra -Type 'intune/*') | Should -BeNullOrEmpty
    }

    It 'reports a file that is not valid JSON and lists the others' {
        $folder = Join-Path $TestDrive 'broken'
        Copy-Item -Path $script:CataloguePath -Destination $folder -Recurse
        Set-Content -LiteralPath (Join-Path $folder 'entra/zz-broken.json') -Value '{ not json'
        $entries = @(Get-MtBackupCatalogue -CataloguePath $folder -ErrorVariable problems -ErrorAction SilentlyContinue)
        $entries.Count | Should -Be 5
        "$problems" | Should -Match 'zz-broken.json'
    }

    It 'warns when the catalogue folder does not exist' {
        $entries = Get-MtBackupCatalogue -CataloguePath (Join-Path $TestDrive 'none') -WarningVariable warnings -WarningAction SilentlyContinue
        $entries | Should -BeNullOrEmpty
        "$warnings" | Should -Match 'does not exist'
    }

    It 'reads the catalogue that ships with the module by default' {
        $expected = Join-Path (Get-Module Maester).ModuleBase 'assets/backup/catalogue'
        Mock -ModuleName Maester Test-Path { $false } -ParameterFilter { $LiteralPath -eq $expected }
        $null = Get-MtBackupCatalogue -WarningVariable warnings -WarningAction SilentlyContinue
        Should -Invoke -ModuleName Maester Test-Path -Times 1 -ParameterFilter { $LiteralPath -eq $expected }
    }

    It 'redacts the secret <Property> of <Type> in the shipped catalogue' -ForEach @(
        @{ Type = 'entra/identity-b2x-user-flow'; Property = 'clientSecret' }
        @{ Type = 'entra/social-identity-provider'; Property = 'clientSecret' }
        @{ Type = 'intune/azure-network-connection-windows365'; Property = 'adDomainPassword' }
        @{ Type = 'intune/device-configuration'; Property = 'kioskModeExitCode' }
    ) {
        $entry = Get-MtBackupCatalogue -Type $Type
        $entry | Should -Not -BeNullOrEmpty
        @($entry.redact) | Should -Contain $Property
    }
}
