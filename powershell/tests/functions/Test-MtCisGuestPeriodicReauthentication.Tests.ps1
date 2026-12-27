Describe 'Test-MtCisGuestPeriodicReauthentication (CIS M365 v8.0.0 5.2.2.18)' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Test-MtCisGuestPeriodicReauthentication

        function New-GuestPolicy {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper that only builds test data.')]
            param(
                [hashtable] $Users = @{ includeUsers = @('All') },
                [hashtable] $Frequency = @{ isEnabled = $true; frequencyInterval = 'timeBased'; type = 'hours'; value = 24 },
                [string[]] $ExcludeApplications = @(),
                [hashtable] $Extra = @{}
            )
            $conditions = @{ users = $Users; applications = @{ includeApplications = @('All'); excludeApplications = $ExcludeApplications } }
            foreach ($k in $Extra.Keys) { $conditions[$k] = $Extra[$k] }
            @{ displayName = 'Guests'; state = 'enabled'; conditions = $conditions; sessionControls = @{ signInFrequency = $Frequency } } | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        }
        $script:allGuestTypes = @{
            includeUsers                 = @()
            includeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'internalGuest,b2bCollaborationGuest,otherExternalUser'; externalTenants = @{ membershipKind = 'all' } }
        }
    }

    BeforeEach {
        $script:policy = $null
        Mock -ModuleName Maester Get-MtConditionalAccessPolicy { $script:policy }
        Mock -ModuleName Maester Add-MtTestResultDetail { }
    }

    It 'passes a policy for all users with 24 hours' {
        $script:policy = New-GuestPolicy
        Test-MtCisGuestPeriodicReauthentication | Should -BeTrue
    }

    It 'passes a policy for the three guest types from all external tenants with 1 day' {
        $script:policy = New-GuestPolicy -Users $script:allGuestTypes -Frequency @{ isEnabled = $true; frequencyInterval = 'timeBased'; type = 'days'; value = 1 }
        Test-MtCisGuestPeriodicReauthentication | Should -BeTrue
    }

    It 'fails when a guest type is missing' {
        $users = @{ includeUsers = @(); includeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'b2bCollaborationGuest'; externalTenants = @{ membershipKind = 'all' } } }
        $script:policy = New-GuestPolicy -Users $users
        Test-MtCisGuestPeriodicReauthentication | Should -BeFalse
    }

    It 'fails the three guest types when only selected external tenants are included' {
        $users = @{ includeUsers = @(); includeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'internalGuest,b2bCollaborationGuest,otherExternalUser'; externalTenants = @{ membershipKind = 'enumerated'; members = @('tenant-id') } } }
        $script:policy = New-GuestPolicy -Users $users
        Test-MtCisGuestPeriodicReauthentication | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*Includes all guest and external user types*' }
    }

    It 'fails a policy for all users that excludes guests and external users' {
        $users = @{ includeUsers = @('All'); excludeUsers = @('GuestsOrExternalUsers') }
        $script:policy = New-GuestPolicy -Users $users
        Test-MtCisGuestPeriodicReauthentication | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Result -like '*Excludes no guest or external user type*' }
    }

    It 'fails a policy for all users that excludes guest types' {
        $users = @{ includeUsers = @('All'); excludeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'b2bCollaborationGuest'; externalTenants = @{ membershipKind = 'all' } } }
        $script:policy = New-GuestPolicy -Users $users
        Test-MtCisGuestPeriodicReauthentication | Should -BeFalse
    }

    It 'fails 2 days' {
        $script:policy = New-GuestPolicy -Frequency @{ isEnabled = $true; frequencyInterval = 'timeBased'; type = 'days'; value = 2 }
        Test-MtCisGuestPeriodicReauthentication | Should -BeFalse
    }

    It 'passes every time (stricter than CIS v8)' {
        $script:policy = New-GuestPolicy -Frequency @{ isEnabled = $true; frequencyInterval = 'everyTime' }
        Test-MtCisGuestPeriodicReauthentication | Should -BeTrue
    }

    It 'fails a policy narrowed to a location' {
        $script:policy = New-GuestPolicy -Extra @{ locations = @{ includeLocations = @('some-location'); excludeLocations = @() } }
        Test-MtCisGuestPeriodicReauthentication | Should -BeFalse
    }

    It 'asks for investigation when an application is excluded' {
        $script:policy = New-GuestPolicy -ExcludeApplications @('application-id')
        Test-MtCisGuestPeriodicReauthentication | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter { $Investigate }
    }
}
