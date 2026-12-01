BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    Use-MtModuleFunction -Name 'Test-MtCisaUnmanagedRoleAssignment'
}

Describe 'Test-MtCisaUnmanagedRoleAssignment' {
    BeforeAll {
        $script:breakGlassUser = '11111111-1111-1111-1111-111111111111'
        $script:breakGlassGroup = '22222222-2222-2222-2222-222222222222'
        $script:otherUser = '33333333-3333-3333-3333-333333333333'

        function New-TestAssignment {
            param([string] $Id, [string] $Type = 'user')
            [pscustomobject]@{
                principalId  = $Id
                createdUsing = $null
                scheduleInfo = [pscustomobject]@{ startDateTime = $null }
                principal    = [pscustomobject]@{ '@odata.type' = "#microsoft.graph.$Type"; id = $Id; displayName = "Principal $Id" }
            }
        }
    }

    BeforeEach {
        $script:assignments = @()
        $script:resultMarkdown = $null
        Mock -ModuleName Maester Get-MtRole {
            [pscustomobject]@{ id = 'global-admin-role'; displayName = 'Global Administrator' }
        }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            if ($RelativeUri -eq 'roleManagement/directory/roleAssignmentSchedules') {
                return $script:assignments
            }
            # Emergency access account lookup, by object ID or user principal name.
            if ($RelativeUri -eq 'users/breakglass@contoso.com') {
                return [pscustomobject]@{ id = $script:breakGlassUser; displayName = 'Break Glass' }
            }
            [pscustomobject]@{ id = ($RelativeUri -split '/')[-1]; displayName = 'Break Glass' }
        }
        Mock -ModuleName Maester Add-MtTestResultDetail { $script:resultMarkdown = $Result }
    }

    It 'Fails for an unmanaged assignment when no emergency access accounts are configured' {
        $script:assignments = @(New-TestAssignment -Id $script:breakGlassUser)

        Test-MtCisaUnmanagedRoleAssignment | Should -BeFalse
        $script:resultMarkdown | Should -Match $script:breakGlassUser
    }

    It 'Passes when only a configured emergency access user (by <Property>) has an unmanaged assignment' -ForEach @(
        @{ Property = 'Id'; Account = @{ Id = '11111111-1111-1111-1111-111111111111'; Type = 'User' } }
        @{ Property = 'UserPrincipalName'; Account = @{ UserPrincipalName = 'breakglass@contoso.com'; Type = 'User' } }
    ) {
        $script:assignments = @(New-TestAssignment -Id $script:breakGlassUser)

        Test-MtCisaUnmanagedRoleAssignment -EmergencyAccessAccounts ([pscustomobject]$Account) | Should -BeTrue
        $script:resultMarkdown | Should -Not -Match $script:breakGlassUser
    }

    It 'Passes when only a configured emergency access group has an unmanaged assignment' {
        $script:assignments = @(New-TestAssignment -Id $script:breakGlassGroup -Type 'group')
        $account = [pscustomobject]@{ Id = $script:breakGlassGroup; Type = 'Group' }

        Test-MtCisaUnmanagedRoleAssignment -EmergencyAccessAccounts $account | Should -BeTrue
    }

    It 'Fails and lists only the principals that are not emergency access accounts' {
        $script:assignments = @(
            New-TestAssignment -Id $script:breakGlassUser
            New-TestAssignment -Id $script:otherUser
        )
        $account = [pscustomobject]@{ Id = $script:breakGlassUser; Type = 'User' }

        Test-MtCisaUnmanagedRoleAssignment -EmergencyAccessAccounts $account | Should -BeFalse
        $script:resultMarkdown | Should -Match $script:otherUser
        $script:resultMarkdown | Should -Not -Match $script:breakGlassUser
    }
}
