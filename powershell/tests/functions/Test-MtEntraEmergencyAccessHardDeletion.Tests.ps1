Describe 'Test-MtEntraEmergencyAccessHardDeletion' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # Check functions that became native tests are not exported.
        Use-MtModuleFunction -Name Test-MtEntraEmergencyAccessHardDeletion

        $script:UserA = 'aaaaaaaa-1111-1111-1111-111111111111'
        $script:UserB = 'bbbbbbbb-2222-2222-2222-222222222222'
        $script:GroupId = 'cccccccc-3333-3333-3333-333333333333'
    }

    BeforeEach {
        $State = @{ Detail = $null; Skipped = $null; Reason = $null; Accounts = @(); Members = @(); Status = @{} }

        Mock -ModuleName Maester Add-MtTestResultDetail -MockWith {
            param($Result, $SkippedBecause, $SkippedCustomReason)
            $State.Detail = $Result
            $State.Skipped = $SkippedBecause
            $State.Reason = $SkippedCustomReason
        }.GetNewClosure()
        Mock -ModuleName Maester Get-MtEmergencyAccessAccount -MockWith { $State.Accounts }.GetNewClosure()
        Mock -ModuleName Maester Get-MtGroupMember -MockWith { $State.Members }.GetNewClosure()
        Mock -ModuleName Maester Get-MtEntraHardDeletionObjectStatus -MockWith {
            param($Configured)
            $id = ([guid]$Configured.Id).ToString()
            $status = if ($State.Status.ContainsKey($id)) { $State.Status[$id] } else { 'Not protected' }
            [pscustomobject]@{ Type = $Configured.Type; Id = $id; DisplayName = "Name $id"; Status = $status }
        }.GetNewClosure()
    }

    It 'is skipped when no emergency access accounts are configured' {
        Test-MtEntraEmergencyAccessHardDeletion | Should -BeNullOrEmpty
        $State.Skipped | Should -Be 'Custom'
        $State.Reason | Should -Match 'No emergency access accounts are configured'
        Should -Invoke -ModuleName Maester Get-MtEntraHardDeletionObjectStatus -Times 0 -Exactly
    }

    It 'passes when every emergency access account is protected' {
        $State.Accounts = @(
            [pscustomobject]@{ ObjectId = $script:UserA; DisplayName = 'BG1'; Type = 'user' }
            [pscustomobject]@{ ObjectId = $script:UserB; DisplayName = 'BG2'; Type = 'user' }
        )
        $State.Status[$script:UserA] = 'Protected'
        $State.Status[$script:UserB] = 'Protected'

        Test-MtEntraEmergencyAccessHardDeletion -EmergencyAccessAccounts @(@{ Id = $script:UserA }) | Should -BeTrue
        $State.Detail | Should -Match 'All 2 emergency access object\(s\)'
    }

    It 'fails and lists an emergency access account that is not protected' {
        $State.Accounts = @(
            [pscustomobject]@{ ObjectId = $script:UserA; DisplayName = 'BG1'; Type = 'user' }
            [pscustomobject]@{ ObjectId = $script:UserB; DisplayName = 'BG2'; Type = 'user' }
        )
        $State.Status[$script:UserA] = 'Protected'

        Test-MtEntraEmergencyAccessHardDeletion -EmergencyAccessAccounts @(@{ Id = $script:UserA }) | Should -BeFalse
        $State.Detail | Should -Match '1 of 2 emergency access object\(s\)'
        $State.Detail | Should -Match "User \| $($script:UserB) \|.*\| Not protected"
        $State.Detail | Should -Not -Match "\| $($script:UserA) \|"
    }

    It 'checks a configured group and each user in it, once each' {
        $State.Accounts = @(
            [pscustomobject]@{ ObjectId = $script:GroupId; DisplayName = 'BG group'; Type = 'group' }
            [pscustomobject]@{ ObjectId = $script:UserA; DisplayName = 'BG1'; Type = 'user' }
        )
        $State.Members = @(
            [pscustomobject]@{ id = $script:UserA; '@odata.type' = '#microsoft.graph.user' }
            [pscustomobject]@{ id = $script:UserB; '@odata.type' = '#microsoft.graph.user' }
            [pscustomobject]@{ id = 'dddddddd-4444-4444-4444-444444444444'; '@odata.type' = '#microsoft.graph.device' }
        )
        $State.Status[$script:GroupId] = 'Protected'
        $State.Status[$script:UserA] = 'Protected'
        $State.Status[$script:UserB] = 'Soft deleted'

        Test-MtEntraEmergencyAccessHardDeletion -EmergencyAccessAccounts @(@{ Id = $script:GroupId; Type = 'Group' }) | Should -BeFalse
        $State.Detail | Should -Match '1 of 3 emergency access object\(s\)'
        $State.Detail | Should -Match "User \| $($script:UserB) \|.*\| Soft deleted"
        Should -Invoke -ModuleName Maester Get-MtEntraHardDeletionObjectStatus -Times 3 -Exactly
    }
}
