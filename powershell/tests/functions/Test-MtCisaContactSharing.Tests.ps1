Describe 'Test-MtCisaContactSharing' {
    BeforeAll {
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtCisaContactSharing

        function New-TestSharingPolicy {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper that only builds test data.')]
            param(
                [string]$Name,
                # One entry per domain, 'Domain:SharingPolicyAction, SharingPolicyAction'. The domain is a name, * or Anonymous.
                [string[]]$Domains,
                [bool]$Enabled = $true
            )

            return [pscustomobject]@{
                Name             = $Name
                ExchangeObjectId = [guid]::NewGuid().ToString()
                Enabled          = $Enabled
                Domains          = $Domains
            }
        }
    }

    BeforeEach {
        $script:sharingPolicies = @()
        Mock -ModuleName Maester Get-MtExo { return $script:sharingPolicies }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It 'passes when contacts are shared with a specific domain only' {
        $script:sharingPolicies = @(
            New-TestSharingPolicy -Name 'Default' -Domains 'Anonymous:CalendarSharingFreeBusyReviewer', '*:CalendarSharingFreeBusySimple'
            New-TestSharingPolicy -Name 'Partner' -Domains 'partner.example:CalendarSharingFreeBusyDetail, ContactsSharing'
        )

        Test-MtCisaContactSharing | Should -BeTrue

        Should -Invoke Get-MtExo -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Request -eq 'SharingPolicy' }
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result.StartsWith('Well done.') -and $Result -match '\| \[Partner\]\([^)]*\) \| ✅ Pass \|'
        }
    }

    It 'fails when contacts are shared with all domains' {
        $script:sharingPolicies = @(
            New-TestSharingPolicy -Name 'Partner' -Domains 'partner.example:CalendarSharingFreeBusyDetail, ContactsSharing'
            New-TestSharingPolicy -Name 'Everyone' -Domains '*:CalendarSharingFreeBusySimple, ContactsSharing'
        )

        Test-MtCisaContactSharing | Should -BeFalse

        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -match '\| \[Partner\]\([^)]*\) \| ✅ Pass \|' -and $Result -match '\| \[Everyone\]\([^)]*\) \| ❌ Fail \|'
        }
    }

    It 'fails when contacts are shared with anonymous users' {
        $script:sharingPolicies = @(New-TestSharingPolicy -Name 'Public' -Domains 'Anonymous:ContactsSharing')

        Test-MtCisaContactSharing | Should -BeFalse
    }

    It 'passes when the policy that shares contacts with all domains is disabled' {
        $script:sharingPolicies = @(New-TestSharingPolicy -Name 'Everyone' -Domains '*:ContactsSharing' -Enabled $false)

        Test-MtCisaContactSharing | Should -BeTrue
    }
}
