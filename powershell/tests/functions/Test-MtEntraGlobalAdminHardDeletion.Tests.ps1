Describe 'Test-MtEntraGlobalAdminHardDeletion' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtEntraGlobalAdminHardDeletion

        $script:CloudAdmin = 'aaaaaaaa-1111-1111-1111-111111111111'
        $script:SyncedAdmin = 'bbbbbbbb-2222-2222-2222-222222222222'
        $script:GroupId = 'cccccccc-3333-3333-3333-333333333333'
    }

    BeforeEach {
        $State = @{
            Detail = $null; Skipped = $null; Reason = $null; Users = @(); Principals = @(); EligibleChecked = $true
            Status = @{}
        }

        Mock -ModuleName Maester Add-MtTestResultDetail -MockWith {
            param($Result, $SkippedBecause, $SkippedCustomReason)
            $State.Detail = $Result
            $State.Skipped = $SkippedBecause
            $State.Reason = $SkippedCustomReason
        }.GetNewClosure()
        Mock -ModuleName Maester Get-MtDirectoryRoleAssignment -MockWith {
            [pscustomobject]@{
                Assignments     = @($State.Principals | ForEach-Object { [pscustomobject]@{ principal = $_ } })
                EligibleChecked = $State.EligibleChecked
            }
        }.GetNewClosure()
        Mock -ModuleName Maester Get-MtRoleUserSyncStatus -MockWith { $State.Users }.GetNewClosure()
        Mock -ModuleName Maester Get-MtEntraHardDeletionObjectStatus -MockWith {
            param($Configured)
            $id = ([guid]$Configured.Id).ToString()
            $status = if ($State.Status.ContainsKey($id)) { $State.Status[$id] } else { 'Not protected' }
            [pscustomobject]@{ Type = $Configured.Type; Id = $id; DisplayName = "Name $id"; Status = $status }
        }.GetNewClosure()

        function Get-AdminUser {
            param($Id, [bool] $Synced = $false)
            [pscustomobject]@{ id = $Id; displayName = "Admin $Id"; onPremisesSyncEnabled = $Synced }
        }
    }

    It 'is skipped when no cloud-only user or group holds the role' {
        $State.Users = @(Get-AdminUser $script:SyncedAdmin $true)

        Test-MtEntraGlobalAdminHardDeletion | Should -BeNullOrEmpty
        $State.Skipped | Should -Be 'Custom'
        $State.Reason | Should -Match "User \| $($script:SyncedAdmin) \|.*\| Synchronized"
    }

    It 'passes when every cloud-only Global Administrator and group is protected' {
        $State.Users = @(Get-AdminUser $script:CloudAdmin)
        $State.Principals = @([pscustomobject]@{ id = $script:GroupId; '@odata.type' = '#microsoft.graph.group' })
        $State.Status[$script:CloudAdmin] = 'Protected'
        $State.Status[$script:GroupId] = 'Protected'

        Test-MtEntraGlobalAdminHardDeletion | Should -BeTrue
        $State.Detail | Should -Match 'All 2 cloud-only Global Administrator'
    }

    It 'fails for an unprotected cloud-only admin and lists synced admins without failing on them' {
        $State.Users = @(Get-AdminUser $script:CloudAdmin; Get-AdminUser $script:SyncedAdmin $true)

        Test-MtEntraGlobalAdminHardDeletion | Should -BeFalse
        $State.Detail | Should -Match '1 of 1 cloud-only Global Administrator'
        $State.Detail | Should -Match "User \| $($script:CloudAdmin) \|.*\| Not protected"
        $State.Detail | Should -Match '1 Global Administrator\(s\) are synchronized'
        $State.Detail | Should -Match "User \| $($script:SyncedAdmin) \|.*\| Synchronized"
        Should -Invoke -ModuleName Maester Get-MtEntraHardDeletionObjectStatus -Times 1 -Exactly
    }

    It 'checks a role-assignable group that holds the role' {
        $State.Principals = @(
            [pscustomobject]@{ id = $script:GroupId; '@odata.type' = '#microsoft.graph.group' }
            [pscustomobject]@{ id = $script:CloudAdmin; '@odata.type' = '#microsoft.graph.user' }
        )
        $State.Users = @(Get-AdminUser $script:CloudAdmin)
        $State.Status[$script:CloudAdmin] = 'Protected'

        Test-MtEntraGlobalAdminHardDeletion | Should -BeFalse
        $State.Detail | Should -Match "Group \| $($script:GroupId) \|.*\| Not protected"
    }

    It 'says when PIM eligible assignments could not be read' {
        $State.Users = @(Get-AdminUser $script:CloudAdmin)
        $State.Status[$script:CloudAdmin] = 'Protected'
        $State.EligibleChecked = $false

        Test-MtEntraGlobalAdminHardDeletion | Should -BeTrue
        $State.Detail | Should -Match 'PIM eligible assignments were not read'
    }
}
