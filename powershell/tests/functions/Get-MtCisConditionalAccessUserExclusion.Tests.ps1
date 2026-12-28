Describe 'Get-MtCisConditionalAccessUserExclusion' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Get-MtCisConditionalAccessUserExclusion

        function New-TestPolicy {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper that only builds test data.')]
            param([hashtable] $Users)
            @{ displayName = 'Test policy'; conditions = @{ users = $Users } } | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        }
    }

    It 'Returns None when nothing is excluded' {
        Get-MtCisConditionalAccessUserExclusion -Policy (New-TestPolicy @{ includeUsers = @('All') }) | Should -Be 'None'
    }

    It 'Lists excluded users and groups' {
        $policy = New-TestPolicy @{ includeUsers = @('All'); excludeUsers = @('fa4efa4e-0000-4000-8000-000000000001'); excludeGroups = @('fa4efa4e-0000-4000-8000-000000000002') }
        Get-MtCisConditionalAccessUserExclusion -Policy $policy | Should -Be 'users: fa4efa4e-0000-4000-8000-000000000001; groups: fa4efa4e-0000-4000-8000-000000000002'
    }

    It 'Lists excluded guest and external user types for all external tenants' {
        $policy = New-TestPolicy @{ includeUsers = @('All'); excludeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'b2bCollaborationGuest,b2bCollaborationMember'; externalTenants = @{ membershipKind = 'all' } } }
        Get-MtCisConditionalAccessUserExclusion -Policy $policy | Should -Be 'guests: b2bCollaborationGuest, b2bCollaborationMember (all external tenants)'
    }

    It 'Names the external tenants of a guest exclusion' {
        $policy = New-TestPolicy @{ includeUsers = @('All'); excludeGroups = @('fa4efa4e-0000-4000-8000-000000000002'); excludeGuestsOrExternalUsers = @{ guestOrExternalUserTypes = 'b2bDirectConnectUser'; externalTenants = @{ membershipKind = 'enumerated'; members = @('fa4efa4e-0000-4000-8000-0000000000aa') } } }
        Get-MtCisConditionalAccessUserExclusion -Policy $policy | Should -Be 'groups: fa4efa4e-0000-4000-8000-000000000002; guests: b2bDirectConnectUser (tenants: fa4efa4e-0000-4000-8000-0000000000aa)'
    }

    It 'Lists the legacy GuestsOrExternalUsers token in excludeUsers' {
        $policy = New-TestPolicy @{ includeUsers = @('All'); excludeUsers = @('GuestsOrExternalUsers') }
        Get-MtCisConditionalAccessUserExclusion -Policy $policy | Should -Be 'users: GuestsOrExternalUsers'
    }
}
