Describe 'Guest local credential check' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtGuestLocalCredential

        function Get-TestGuest {
            param(
                [string] $Id,
                [string[]] $TenantIssuer = @('contoso.onmicrosoft.com'),
                [string[]] $FederatedIssuer = @(),
                [object] $Enabled = $true,
                [string] $State,
                [switch] $Synced
            )

            $Identities = @(
                foreach ($Issuer in $TenantIssuer) {
                    [pscustomobject]@{ signInType = 'userPrincipalName'; issuer = $Issuer; issuerAssignedId = "$Id@$Issuer" }
                }
                foreach ($Issuer in $FederatedIssuer) {
                    [pscustomobject]@{ signInType = 'federated'; issuer = $Issuer; issuerAssignedId = $null }
                }
            )
            $SyncEnabled = $null
            if ($Synced) {
                $SyncEnabled = $true
            }

            return [pscustomobject]@{
                id                    = $Id
                displayName           = "Guest $Id"
                userPrincipalName     = "$Id@contoso.com"
                accountEnabled        = $Enabled
                externalUserState     = $State
                onPremisesSyncEnabled = $SyncEnabled
                identities            = $Identities
            }
        }
    }

    BeforeEach {
        $script:TestResult = $null
        $script:SkippedBecause = $null

        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result, $SkippedBecause, $SkippedCustomReason)

            $script:TestResult = $Result
            $script:SkippedBecause = $SkippedBecause
        }
    }

    It 'is not applicable when the tenant has no guest' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() }

        Test-MtGuestLocalCredential | Should -BeNullOrEmpty
        $script:SkippedBecause | Should -Be 'NotApplicable'
    }

    It 'is not applicable when every guest is a pending invitation' {
        $Guests = @(Get-TestGuest -Id 'pending' -State 'PendingAcceptance')
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Guests }

        Test-MtGuestLocalCredential | Should -BeNullOrEmpty
        $script:SkippedBecause | Should -Be 'NotApplicable'
    }

    It 'passes when every guest has a federated identity, even beside the tenant sign-in name' {
        $Guests = @(
            Get-TestGuest -Id 'entra' -FederatedIssuer 'ExternalAzureAD' -State 'Accepted'
            Get-TestGuest -Id 'otp' -TenantIssuer @() -FederatedIssuer 'mail' -State 'Accepted'
            Get-TestGuest -Id 'msa' -FederatedIssuer 'MicrosoftAccount' -State 'Accepted'
        )
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Guests }

        Test-MtGuestLocalCredential | Should -BeTrue
        $script:TestResult | Should -Match 'Well done'
        $script:TestResult | Should -Match 'All 3 enabled guest'
    }

    It 'fails and lists each enabled local guest with its account source' {
        $Guests = @(
            Get-TestGuest -Id 'local-cloud'
            Get-TestGuest -Id 'local-synced' -Synced
            Get-TestGuest -Id 'b2b' -FederatedIssuer 'ExternalAzureAD' -State 'Accepted'
        )
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Guests }

        Test-MtGuestLocalCredential | Should -BeFalse
        $script:TestResult | Should -Match 'Found 2 enabled guest'
        $script:TestResult | Should -Match '\[Guest local-cloud\]'
        $script:TestResult | Should -Match '\[Guest local-synced\]'
        $script:TestResult | Should -Match '\| Synced from Active Directory \|'
        $script:TestResult | Should -Match '\| Cloud \|'
        $script:TestResult | Should -Not -Match '\[Guest b2b\]'
    }

    It 'fails for a local guest that accepted an invitation with internal credentials' {
        $Guests = @(Get-TestGuest -Id 'accepted-local' -State 'Accepted')
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Guests }

        Test-MtGuestLocalCredential | Should -BeFalse
        $script:TestResult | Should -Match '\[Guest accepted-local\]'
    }

    It 'lists a disabled local guest without failing the check' {
        $Guests = @(
            Get-TestGuest -Id 'disabled-local' -Enabled $false
            Get-TestGuest -Id 'b2b' -FederatedIssuer 'ExternalAzureAD' -State 'Accepted'
        )
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Guests }

        Test-MtGuestLocalCredential | Should -BeTrue
        $script:TestResult | Should -Match 'All 1 enabled guest'
        $script:TestResult | Should -Match '1 disabled guest'
        $script:TestResult | Should -Match '\[Guest disabled-local\]'
    }

    It 'treats a guest whose enabled state was not returned as enabled' {
        $Guests = @(Get-TestGuest -Id 'unknown-state' -Enabled $null)
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Guests }

        Test-MtGuestLocalCredential | Should -BeFalse
        $script:TestResult | Should -Match '\[Guest unknown-state\]'
    }

    It 'leaves pending invitations out and counts them' {
        $Guests = @(
            Get-TestGuest -Id 'pending' -State 'PendingAcceptance'
            Get-TestGuest -Id 'b2b' -FederatedIssuer 'ExternalAzureAD' -State 'Accepted'
        )
        Mock -ModuleName Maester Invoke-MtGraphRequest { return $Guests }

        Test-MtGuestLocalCredential | Should -BeTrue
        $script:TestResult | Should -Match '1 pending invitation'
        $script:TestResult | Should -Not -Match '\[Guest pending\]'
    }

    It 'reads every guest with its identities from the users endpoint' {
        Mock -ModuleName Maester Invoke-MtGraphRequest { return @() }

        Test-MtGuestLocalCredential | Out-Null
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Exactly -Times 1 -ParameterFilter {
            $RelativeUri -eq 'users' -and
            $Filter -eq "userType eq 'Guest'" -and
            $Select -contains 'identities' -and
            $Select -contains 'externalUserState' -and
            $Select -contains 'accountEnabled'
        }
    }
}
