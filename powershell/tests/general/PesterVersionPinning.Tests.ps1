BeforeDiscovery {
    $repoRoot = (Resolve-Path "$PSScriptRoot/../../..").Path
    $expectations = @(
        @{
            Path     = '.devcontainer/devcontainer.json'
            Pattern  = '"modules":\s*"Pester==6\.2\.0,'
            Because  = 'fresh devcontainers must install the same Pester version as CI'
        }
        @{
            Path     = '.github/workflows/build-validation.yaml'
            # The workflow installs through a retry helper, which takes the module as a hashtable.
            Pattern  = "Name = 'Pester'; MinimumVersion = '6\.2\.0'; MaximumVersion = '6\.2\.0'"
            Because  = 'CI must continue pinning the supported Pester baseline'
        }
        @{
            Path     = '.github/workflows/build-engine.yaml'
            Pattern  = 'Install-Module Pester -MinimumVersion 6\.2\.0 -MaximumVersion 6\.2\.0'
            Because  = 'the engine workflow must use the same Pester baseline as build-validation'
        }
        @{
            Path     = '.github/workflows/eidsca-sync.yaml'
            Pattern  = 'Install-Module Pester -RequiredVersion 6\.2\.0'
            Because  = 'the EIDSCA sync workflow must use the same Pester baseline as CI'
        }
        @{
            Path     = '.github/actions/publish-maester-module/action.yml'
            Pattern  = 'Install-Module Pester -MinimumVersion 6\.2\.0 -MaximumVersion 6\.2\.0'
            Because  = 'the publish action must use the same Pester baseline as CI'
        }
        @{
            Path     = 'build/Test-PSModule.ps1'
            Pattern  = 'Import-Module Pester -RequiredVersion 6\.2\.0'
            Because  = 'module validation should load the supported Pester version explicitly'
        }
        @{
            Path     = 'build/Update-CommandReference.ps1'
            # Doc generation installs through a retry helper that takes the version as a parameter.
            Pattern  = "Install-PinnedModule -Name Pester -Version '6\.2\.0'"
            Because  = 'doc generation should install the supported Pester version when missing'
        }
        @{
            Path     = 'build/Update-CommandReference.ps1'
            Pattern  = 'Import-Module Pester -RequiredVersion 6\.2\.0'
            Because  = 'doc generation should import the supported Pester version explicitly'
        }
        @{
            Path     = 'powershell/tests/pester.ps1'
            Pattern  = 'Import-Module Pester -RequiredVersion 6\.2\.0'
            Because  = 'the repo test runner should import the supported Pester version explicitly'
        }
        @{
            Path     = 'powershell/tests/helpers/Invoke-PesterTestFile.ps1'
            Pattern  = 'Import-Module Pester -RequiredVersion 6\.2\.0'
            Because  = 'the per-file test helper runs in its own process and pins Pester itself'
        }
        @{
            Path     = 'docs/examples/multi-tenant-pipeline.yml'
            # Deliberately still 5.7.1: this is a published example that users run against their
            # own tenants, and Maester supports Pester 5.7.1 or later at run time, so the example
            # stays on the conservative baseline until the maintainers decide to move it.
            Pattern  = "Install-Module 'Pester' -RequiredVersion 5\.7\.1"
            Because  = 'the published Azure DevOps example stays on the conservative baseline'
        }
    )
}

Describe 'Pester version pinning' -ForEach @{ RepoRoot = $repoRoot; Expectations = $expectations } {
    It '<_.Path> contains the expected Pester pin' -ForEach $Expectations {
        $content = Get-Content -Path (Join-Path $RepoRoot $_.Path) -Raw
        $content | Should -Match $_.Pattern -Because $_.Because
    }
}
