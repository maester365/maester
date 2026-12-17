Describe 'Test-MtCisAllMembersMfaCapable (CIS.M365.5.2.3.4)' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # The native-test function is not exported; reach it the same way the other native tests do.
        Use-MtModuleFunction -Name Test-MtCisAllMembersMfaCapable

        $script:GroupId = 'fa4efa4e-0000-4000-8000-0000000b0001'
        $script:MemberId = 'fa4efa4e-0000-4000-8000-0000000a0003'
    }

    BeforeEach {
        $script:TestResult = $null
        Mock -ModuleName Maester Add-MtTestResultDetail { $script:TestResult = $Result }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            if ($RelativeUri -like 'reports/*') {
                return @([pscustomobject]@{ id = $script:MemberId; userType = 'Member'; userDisplayName = 'Break glass'; userPrincipalName = 'bg@contoso.onmicrosoft.com'; isAdmin = $true })
            }
            if ($RelativeUri -eq "groups/$($script:GroupId)/transitiveMembers") { return @([pscustomobject]@{ id = $script:MemberId }) }
            return @()
        }
    }

    It 'labels a member of a configured emergency access group' {
        Mock -ModuleName Maester Get-MtEmergencyAccessAccount { [pscustomobject]@{ ObjectId = $script:GroupId; Type = 'group' } }

        Test-MtCisAllMembersMfaCapable -EmergencyAccessAccounts @(@{ Id = $script:GroupId; Type = 'group' }) | Should -BeFalse
        $script:TestResult | Should -Match 'bg\\@contoso\.onmicrosoft\.com.*[Ee]mergency access'
    }

    It 'still reports the user when the emergency access setting cannot be resolved' {
        Mock -ModuleName Maester Get-MtEmergencyAccessAccount { throw 'Could not resolve configured emergency access object(s)' }

        Test-MtCisAllMembersMfaCapable -EmergencyAccessAccounts @(@{ Id = $script:GroupId; Type = 'group' }) | Should -BeFalse
        $script:TestResult | Should -Match 'bg\\@contoso\.onmicrosoft\.com'
        $script:TestResult | Should -Not -Match '[Ee]mergency access'
    }
}
