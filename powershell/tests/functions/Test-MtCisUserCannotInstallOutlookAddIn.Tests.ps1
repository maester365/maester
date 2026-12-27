Describe 'Test-MtCisUserCannotInstallOutlookAddIn' -Tag 'Unit' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisUserCannotInstallOutlookAddIn
    }

    It 'returns the result of MT.1041 (<Expected>)' -ForEach @(
        @{ Expected = $true }
        @{ Expected = $false }
    ) {
        $script:Expected = $Expected
        Mock -ModuleName Maester Test-MtExoOutlookAddin { $script:Expected }

        Test-MtCisUserCannotInstallOutlookAddIn | Should -Be $Expected
        Should -Invoke Test-MtExoOutlookAddin -ModuleName Maester -Times 1 -Exactly
    }
}
