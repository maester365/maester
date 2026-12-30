Describe 'Test-MtSharedMfaPhoneNumber (MT.1320)' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\Maester.psd1" -Force
        . "$PSScriptRoot\..\helpers\Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtSharedMfaPhoneNumber
    }

    BeforeEach {
        $script:capturedResult = $null
        Mock Add-MtTestResultDetail -ModuleName Maester {
            param($Result, $SkippedBecause, $SkippedCustomReason, [switch]$Investigate)
            $script:capturedResult = [pscustomobject]@{
                Result              = $Result
                SkippedBecause      = $SkippedBecause
                SkippedCustomReason = $SkippedCustomReason
                Investigate         = [bool]$Investigate
            }
        }
    }

    It 'Skips as NotApplicable when no users have phone authentication methods registered' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'reports/authenticationMethods/userRegistrationDetails' } {
            @(
                [pscustomobject]@{ id = 'u1'; userPrincipalName = 'alice@contoso.com'; userDisplayName = 'Alice'; methodsRegistered = @('microsoftAuthenticatorPush') }
                [pscustomobject]@{ id = 'u2'; userPrincipalName = 'bob@contoso.com'; userDisplayName = 'Bob'; methodsRegistered = @('fido2SecurityKey') }
            )
        }

        $result = Test-MtSharedMfaPhoneNumber
        $result | Should -BeNullOrEmpty
        $script:capturedResult.SkippedBecause | Should -Be 'NotApplicable'
        $script:capturedResult.Result | Should -Match 'No users in this tenant have a phone number registered'
    }

    It 'Passes when a phone number is registered on three or fewer accounts (threshold boundary)' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'reports/authenticationMethods/userRegistrationDetails' } {
            @(
                [pscustomobject]@{ id = 'u1'; userPrincipalName = 'u1@contoso.com'; userDisplayName = 'User 1'; methodsRegistered = @('mobilePhone') }
                [pscustomobject]@{ id = 'u2'; userPrincipalName = 'u2@contoso.com'; userDisplayName = 'User 2'; methodsRegistered = @('alternateMobilePhone') }
                [pscustomobject]@{ id = 'u3'; userPrincipalName = 'u3@contoso.com'; userDisplayName = 'User 3'; methodsRegistered = @('officePhone') }
                [pscustomobject]@{ id = 'u4'; userPrincipalName = 'u4@contoso.com'; userDisplayName = 'User 4'; methodsRegistered = @('microsoftAuthenticatorPush') }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -is [array] -and $RelativeUri[0] -like 'users/*/authentication/phoneMethods' } {
            @(
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u1')/authentication/phoneMethods/`$entity"; id = 'm1'; phoneNumber = '+1 555-010-1234'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u2')/authentication/phoneMethods/`$entity"; id = 'm2'; phoneNumber = '+15550101234'; phoneType = 'alternateMobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u3')/authentication/phoneMethods/`$entity"; id = 'm3'; phoneNumber = '+1 (555) 010-1234'; phoneType = 'office' }
            )
        }

        Test-MtSharedMfaPhoneNumber | Should -BeTrue
        $script:capturedResult.Result | Should -Match 'Well done'
        Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $RelativeUri -is [array] -and $RelativeUri.Count -eq 3
        }
    }

    It 'Deduplicates multiple phone method types on the same user account' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'reports/authenticationMethods/userRegistrationDetails' } {
            @(
                [pscustomobject]@{ id = 'u1'; userPrincipalName = 'u1@contoso.com'; userDisplayName = 'User 1'; methodsRegistered = @('mobilePhone', 'alternateMobilePhone') }
                [pscustomobject]@{ id = 'u2'; userPrincipalName = 'u2@contoso.com'; userDisplayName = 'User 2'; methodsRegistered = @('mobilePhone') }
                [pscustomobject]@{ id = 'u3'; userPrincipalName = 'u3@contoso.com'; userDisplayName = 'User 3'; methodsRegistered = @('mobilePhone') }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -is [array] -and $RelativeUri[0] -like 'users/*/authentication/phoneMethods' } {
            @(
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u1')/authentication/phoneMethods/`$entity"; id = 'm1'; phoneNumber = '+1 555-010-1234'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u1')/authentication/phoneMethods/`$entity"; id = 'm1b'; phoneNumber = '+15550101234'; phoneType = 'alternateMobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u2')/authentication/phoneMethods/`$entity"; id = 'm2'; phoneNumber = '+1 555-010-1234'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u3')/authentication/phoneMethods/`$entity"; id = 'm3'; phoneNumber = '+1 555-010-1234'; phoneType = 'mobile' }
            )
        }

        Test-MtSharedMfaPhoneNumber | Should -BeTrue
    }

    It 'Treats different phone extensions as distinct phone numbers' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'reports/authenticationMethods/userRegistrationDetails' } {
            @(
                [pscustomobject]@{ id = 'u1'; userPrincipalName = 'u1@contoso.com'; userDisplayName = 'User 1'; methodsRegistered = @('officePhone') }
                [pscustomobject]@{ id = 'u2'; userPrincipalName = 'u2@contoso.com'; userDisplayName = 'User 2'; methodsRegistered = @('officePhone') }
                [pscustomobject]@{ id = 'u3'; userPrincipalName = 'u3@contoso.com'; userDisplayName = 'User 3'; methodsRegistered = @('officePhone') }
                [pscustomobject]@{ id = 'u4'; userPrincipalName = 'u4@contoso.com'; userDisplayName = 'User 4'; methodsRegistered = @('officePhone') }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -is [array] -and $RelativeUri[0] -like 'users/*/authentication/phoneMethods' } {
            @(
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u1')/authentication/phoneMethods/`$entity"; id = 'm1'; phoneNumber = '+1 555-010-1234 x101'; phoneType = 'office' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u2')/authentication/phoneMethods/`$entity"; id = 'm2'; phoneNumber = '+1 555-010-1234 x102'; phoneType = 'office' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u3')/authentication/phoneMethods/`$entity"; id = 'm3'; phoneNumber = '+1 555-010-1234 x103'; phoneType = 'office' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u4')/authentication/phoneMethods/`$entity"; id = 'm4'; phoneNumber = '+1 555-010-1234 x104'; phoneType = 'office' }
            )
        }

        Test-MtSharedMfaPhoneNumber | Should -BeTrue
    }

    It 'Fails and reports masked number when more than three accounts share the same normalized phone number' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'reports/authenticationMethods/userRegistrationDetails' } {
            @(
                [pscustomobject]@{ id = 'u1'; userPrincipalName = 'u1@contoso.com'; userDisplayName = 'User 1'; methodsRegistered = @('mobilePhone') }
                [pscustomobject]@{ id = 'u2'; userPrincipalName = 'u2@contoso.com'; userDisplayName = 'User 2'; methodsRegistered = @('mobilePhone') }
                [pscustomobject]@{ id = 'u3'; userPrincipalName = 'u3@contoso.com'; userDisplayName = 'User 3'; methodsRegistered = @('alternateMobilePhone') }
                [pscustomobject]@{ id = 'u4'; userPrincipalName = 'u4@contoso.com'; userDisplayName = 'User 4'; methodsRegistered = @('officePhone') }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -is [array] -and $RelativeUri[0] -like 'users/*/authentication/phoneMethods' } {
            @(
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u1')/authentication/phoneMethods/`$entity"; id = 'm1'; phoneNumber = '+1 555-010-1234'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u2')/authentication/phoneMethods/`$entity"; id = 'm2'; phoneNumber = '+15550101234'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u3')/authentication/phoneMethods/`$entity"; id = 'm3'; phoneNumber = '+1 (555) 010.1234'; phoneType = 'alternateMobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u4')/authentication/phoneMethods/`$entity"; id = 'm4'; phoneNumber = '+1 555 010 1234'; phoneType = 'office' }
            )
        }

        Test-MtSharedMfaPhoneNumber | Should -BeFalse
        $script:capturedResult.Result | Should -Match 'Found 1 MFA phone number\(s\) registered on more than 3 user accounts'
        $script:capturedResult.Result | Should -Match '\+1\*{6}1234'
        $script:capturedResult.Result | Should -Not -Match '555-010-1234'
        $script:capturedResult.Result | Should -Match 'u1\\?@contoso\.com'
        $script:capturedResult.Result | Should -Match 'u4\\?@contoso\.com'
    }

    It 'Honors a custom MaximumAccountsPerPhoneNumber threshold parameter' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'reports/authenticationMethods/userRegistrationDetails' } {
            @(
                [pscustomobject]@{ id = 'u1'; userPrincipalName = 'u1@contoso.com'; userDisplayName = 'User 1'; methodsRegistered = @('mobilePhone') }
                [pscustomobject]@{ id = 'u2'; userPrincipalName = 'u2@contoso.com'; userDisplayName = 'User 2'; methodsRegistered = @('mobilePhone') }
                [pscustomobject]@{ id = 'u3'; userPrincipalName = 'u3@contoso.com'; userDisplayName = 'User 3'; methodsRegistered = @('mobilePhone') }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -is [array] -and $RelativeUri[0] -like 'users/*/authentication/phoneMethods' } {
            @(
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u1')/authentication/phoneMethods/`$entity"; id = 'm1'; phoneNumber = '+1 555-010-1234'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u2')/authentication/phoneMethods/`$entity"; id = 'm2'; phoneNumber = '+1 555-010-1234'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u3')/authentication/phoneMethods/`$entity"; id = 'm3'; phoneNumber = '+1 555-010-1234'; phoneType = 'mobile' }
            )
        }

        Test-MtSharedMfaPhoneNumber -MaximumAccountsPerPhoneNumber 2 | Should -BeFalse
        $script:capturedResult.Result | Should -Match 'more than 2 user accounts'
    }

    It 'Returns Investigate and does not compare when Graph returns masked phone numbers' {
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -eq 'reports/authenticationMethods/userRegistrationDetails' } {
            @(
                [pscustomobject]@{ id = 'u1'; userPrincipalName = 'u1@contoso.com'; userDisplayName = 'User 1'; methodsRegistered = @('mobilePhone') }
                [pscustomobject]@{ id = 'u2'; userPrincipalName = 'u2@contoso.com'; userDisplayName = 'User 2'; methodsRegistered = @('mobilePhone') }
                [pscustomobject]@{ id = 'u3'; userPrincipalName = 'u3@contoso.com'; userDisplayName = 'User 3'; methodsRegistered = @('mobilePhone') }
                [pscustomobject]@{ id = 'u4'; userPrincipalName = 'u4@contoso.com'; userDisplayName = 'User 4'; methodsRegistered = @('mobilePhone') }
            )
        }
        Mock Invoke-MtGraphRequest -ModuleName Maester -ParameterFilter { $RelativeUri -is [array] -and $RelativeUri[0] -like 'users/*/authentication/phoneMethods' } {
            @(
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u1')/authentication/phoneMethods/`$entity"; id = 'm1'; phoneNumber = '+1 555-010-1234'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u2')/authentication/phoneMethods/`$entity"; id = 'm2'; phoneNumber = '+1 *******34'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u3')/authentication/phoneMethods/`$entity"; id = 'm3'; phoneNumber = '+1 *******34'; phoneType = 'mobile' }
                [pscustomobject]@{ '@odata.context' = "https://graph.microsoft.com/v1.0/`$metadata#users('u4')/authentication/phoneMethods/`$entity"; id = 'm4'; phoneNumber = '+1 *******34'; phoneType = 'mobile' }
            )
        }

        $result = Test-MtSharedMfaPhoneNumber
        $result | Should -BeNullOrEmpty
        $script:capturedResult.Investigate | Should -BeTrue
        $script:capturedResult.Result | Should -Match 'masked phone numbers'
        $script:capturedResult.Result | Should -Match 'Global Reader'
    }
}
