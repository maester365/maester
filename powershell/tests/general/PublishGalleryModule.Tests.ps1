# How CI uploads the module to the PowerShell Gallery (.github/scripts/Publish-GalleryModule.ps1).
Describe 'Publish-GalleryModule' {
    BeforeAll {
        . "$PSScriptRoot/../../../.github/scripts/Publish-GalleryModule.ps1"
        $script:tooLarge = 'Response status code does not indicate success: 413 (Payload Too Large).'
        $script:publish = @{ Path = './publish/Maester'; Version = '3.2.0-preview04'; ApiKey = 'key'; DelaySeconds = 1, 1, 1 }
    }

    BeforeEach {
        $script:uploads = 0
        Mock Start-Sleep {}
        Mock Write-Host {}
        Mock Test-GalleryModuleVersion { $false }
        Mock Publish-Module { $script:uploads++ }
    }

    It 'Uploads once when the Gallery accepts the module' {
        Publish-GalleryModule @publish
        Should -Invoke Publish-Module -Times 1 -Exactly -ParameterFilter { $Path -eq './publish/Maester' -and $NuGetApiKey -eq 'key' }
        Should -Not -Invoke Start-Sleep
    }

    It 'Uploads again when the Gallery refused the module and does not have it' {
        Mock Publish-Module { $script:uploads++; if ($script:uploads -lt 3) { Write-Error $script:tooLarge } }
        Publish-GalleryModule @publish
        $script:uploads | Should -Be 3
    }

    It 'Uploads again when the Gallery does not say whether it has the version' {
        Mock Test-GalleryModuleVersion { $null }
        Mock Publish-Module { $script:uploads++; if ($script:uploads -lt 2) { Write-Error $script:tooLarge } }
        Publish-GalleryModule @publish
        $script:uploads | Should -Be 2
    }

    It 'Does not upload again when the version reached the Gallery despite the error' {
        Mock Test-GalleryModuleVersion { $script:uploads -gt 0 }
        Mock Publish-Module { $script:uploads++; Write-Error $script:tooLarge }
        Publish-GalleryModule @publish
        $script:uploads | Should -Be 1
    }

    It 'Fails with the error of the Gallery when every upload is refused' {
        Mock Publish-Module { $script:uploads++; Write-Error $script:tooLarge }
        { Publish-GalleryModule @publish } | Should -Throw '*413 (Payload Too Large)*'
        $script:uploads | Should -Be 3
    }

    It 'Does not try again when the Gallery refuses the API key' {
        Mock Publish-Module { $script:uploads++; Write-Error 'Response status code does not indicate success: 403 (Forbidden).' }
        { Publish-GalleryModule @publish } | Should -Throw '*403 (Forbidden)*'
        $script:uploads | Should -Be 1
    }

    It 'Fails without an upload when the version was already on the Gallery' {
        Mock Test-GalleryModuleVersion { $true }
        { Publish-GalleryModule @publish } | Should -Throw '*already on the PowerShell Gallery*'
        $script:uploads | Should -Be 0
    }
}

Describe 'Test-GalleryModuleVersion' {
    BeforeAll {
        . "$PSScriptRoot/../../../.github/scripts/Publish-GalleryModule.ps1"
    }

    It 'Returns <Expected> for status <Status>' -ForEach @(
        @{ Status = 200; Expected = $true }
        @{ Status = 404; Expected = $false }
        @{ Status = 503; Expected = $null }
    ) {
        Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = $Status } }
        Test-GalleryModuleVersion -Name 'Maester' -Version '3.2.0-preview04' | Should -Be $Expected
    }

    It 'Returns nothing when the Gallery cannot be reached' {
        Mock Invoke-WebRequest { throw 'No connection' }
        Test-GalleryModuleVersion -Name 'Maester' -Version '3.2.0-preview04' | Should -BeNullOrEmpty
    }
}
