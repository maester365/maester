Describe 'Test-MtCisAttachmentFilterComprehensive (CIS M365 v8.0.0 2.1.11)' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisAttachmentFilterComprehensive

        # The extension list as the test declares it.
        $source = Get-Content -LiteralPath "$PSScriptRoot/../../../tests/cis/Test.CIS.M365.2.1.11.ps1" -Raw
        $block = [regex]::Match($source, '\$L2Extensions = @\((?<list>[^)]*)\)').Groups['list'].Value
        $script:extensions = @([regex]::Matches($block, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })

        function Set-Policy {
            param([string[]] $FileTypes)
            $script:policies = @([pscustomobject]@{ Identity = 'Comprehensive'; Name = 'Comprehensive'; Id = 'Comprehensive'; EnableFileFilter = $true; FileTypes = $FileTypes })
        }
    }

    BeforeEach {
        $script:policies = @()
        Mock -ModuleName Maester Get-MtExo -ParameterFilter { $Request -eq 'MalwareFilterPolicy' } { $script:policies }
        Mock -ModuleName Maester Get-MtExo -ParameterFilter { $Request -eq 'MalwareFilterRule' } { @([pscustomobject]@{ Name = 'Rule'; State = 'Enabled'; MalwareFilterPolicy = 'Comprehensive' }) }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It 'uses the 187 extensions of CIS v8, including mobileconfig' {
        $script:extensions | Should -HaveCount 187
        @($script:extensions | Sort-Object -Unique) | Should -HaveCount 187
        $script:extensions | Should -Contain 'mobileconfig'
    }

    It 'passes with 18 extensions missing' {
        Set-Policy -FileTypes @($script:extensions | Select-Object -Skip 18)
        Test-MtCisAttachmentFilterComprehensive | Should -BeTrue
    }

    It 'fails with 19 extensions missing' {
        Set-Policy -FileTypes @($script:extensions | Select-Object -Skip 19)
        Test-MtCisAttachmentFilterComprehensive | Should -BeFalse
    }

    It 'fails and lists each policy with its file-type count when none has more than 120' {
        Set-Policy -FileTypes @($script:extensions | Select-Object -First 50)
        Test-MtCisAttachmentFilterComprehensive | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*None of the 1 anti-malware policies blocks more than 120 file types*' -and $Result -like '*| Comprehensive | 50 | On |*' }
    }

    It 'fails and says so when no policy is returned' {
        Test-MtCisAttachmentFilterComprehensive | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like 'No anti-malware policy was returned*' }
    }
}
