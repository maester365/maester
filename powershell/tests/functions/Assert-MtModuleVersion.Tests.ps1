Describe 'Assert-MtModuleVersion' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        $folder = New-Item -Path (Join-Path $TestDrive 'MtFakeCloudModule') -ItemType Directory
        'function Connect-MtFakeCloud { }' | Set-Content (Join-Path $folder 'MtFakeCloudModule.psm1')
        New-ModuleManifest -Path (Join-Path $folder 'MtFakeCloudModule.psd1') -RootModule 'MtFakeCloudModule.psm1' -ModuleVersion '3.10.1' -FunctionsToExport 'Connect-MtFakeCloud'
        Import-Module (Join-Path $folder 'MtFakeCloudModule.psd1') -Global
    }

    AfterAll {
        Remove-Module MtFakeCloudModule -ErrorAction SilentlyContinue
    }

    It 'names the module, the version it needs and what to do when the module is too old' {
        { InModuleScope Maester { Assert-MtModuleVersion -Command Connect-MtFakeCloud -Module MtFakeCloudModule -MinimumVersion 3.11.1 -Cloud Bleu } } |
            Should -Throw 'Bleu needs MtFakeCloudModule 3.11.1 or later, not 3.10.1. Update it, then restart PowerShell.'
    }

    It 'accepts version <Minimum> when 3.10.1 is loaded' -ForEach @(
        @{ Minimum = '3.10.1' }
        @{ Minimum = '3.9.2' }
    ) {
        InModuleScope Maester -Parameters @{ Minimum = $Minimum } {
            param($Minimum)
            { Assert-MtModuleVersion -Command Connect-MtFakeCloud -Module MtFakeCloudModule -MinimumVersion $Minimum -Cloud Bleu } | Should -Not -Throw
        }
    }

    It 'ignores a command that another module provides' {
        InModuleScope Maester {
            { Assert-MtModuleVersion -Command Connect-MtFakeCloud -Module ExchangeOnlineManagement -MinimumVersion 3.11.1 -Cloud Bleu } | Should -Not -Throw
        }
    }

    It 'leaves a missing command to the connect step' {
        InModuleScope Maester {
            { Assert-MtModuleVersion -Command Connect-MtNoSuchCloud -Module MtFakeCloudModule -MinimumVersion 3.11.1 -Cloud Bleu } | Should -Not -Throw
        }
    }
}
