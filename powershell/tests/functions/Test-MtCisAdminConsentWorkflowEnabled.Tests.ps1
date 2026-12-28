Describe 'Test-MtCisAdminConsentWorkflowEnabled (CIS M365 v8.0.0 5.1.5.2)' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisAdminConsentWorkflowEnabled
    }

    BeforeEach {
        $script:policy = [PSCustomObject]@{
            isEnabled       = $true
            notifyReviewers = $true
            reviewers       = @([PSCustomObject]@{ query = '/v1.0/users/11111111-1111-1111-1111-111111111111'; queryType = 'MicrosoftGraph' })
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest { $script:policy }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It 'passes when the workflow is on, notifies reviewers and has a reviewer' {
        Test-MtCisAdminConsentWorkflowEnabled | Should -BeTrue
    }

    It 'fails when no reviewer is selected' {
        $script:policy.reviewers = @()
        Test-MtCisAdminConsentWorkflowEnabled | Should -BeFalse
    }

    It 'fails when reviewers are not notified' {
        $script:policy.notifyReviewers = $false
        Test-MtCisAdminConsentWorkflowEnabled | Should -BeFalse
    }

    It 'fails when the workflow is off' {
        $script:policy.isEnabled = $false
        Test-MtCisAdminConsentWorkflowEnabled | Should -BeFalse
    }
}
