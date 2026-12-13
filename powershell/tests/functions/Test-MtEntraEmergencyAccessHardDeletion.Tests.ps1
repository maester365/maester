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
        $State = @{ Detail = $null; Skipped = $null; Reason = $null; Accounts = @(); Members = @{}; Status = @{} }

        Mock -ModuleName Maester Add-MtTestResultDetail -MockWith {
            param($Result, $SkippedBecause, $SkippedCustomReason)
            $State.Detail = $Result
            $State.Skipped = $SkippedBecause
            $State.Reason = $SkippedCustomReason
        }.GetNewClosure()
        Mock -ModuleName Maester Get-MtEmergencyAccessAccount -MockWith { $State.Accounts }.GetNewClosure()
        Mock -ModuleName Maester Get-MtGroupMember -MockWith {
            param($GroupId)
            $State.Members[([guid]$GroupId).ToString()]
        }.GetNewClosure()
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
        $State.Status[$script:UserA] = 'Protected'
        $State.Status[$script:UserB] = 'Protected'

        Test-MtEntraEmergencyAccessHardDeletion -EmergencyAccessAccounts @(
            @{ Id = $script:UserA; Type = 'User' }
            @{ Id = $script:UserB.ToUpperInvariant() }
        ) | Should -BeTrue
        $State.Detail | Should -Match 'All 2 emergency access object\(s\)'
        Should -Invoke -ModuleName Maester Get-MtEmergencyAccessAccount -Times 0 -Exactly
    }

    It 'fails and lists an emergency access account that is not protected' {
        $State.Status[$script:UserA] = 'Protected'

        Test-MtEntraEmergencyAccessHardDeletion -EmergencyAccessAccounts @(
            @{ Id = $script:UserA }
            @{ Id = $script:UserB }
        ) | Should -BeFalse
        $State.Detail | Should -Match '1 of 2 emergency access object\(s\)'
        $State.Detail | Should -Match "User \| $($script:UserB) \|.*\| Not protected"
        $State.Detail | Should -Not -Match "\| $($script:UserA) \|"
    }

    It 'reports an account configured by ID that is soft deleted instead of stopping' {
        $State.Status[$script:UserA] = 'Soft deleted'

        Test-MtEntraEmergencyAccessHardDeletion -EmergencyAccessAccounts @(@{ Id = $script:UserA }) | Should -BeFalse
        $State.Detail | Should -Match "User \| $($script:UserA) \|.*\| Soft deleted"
    }

    It 'resolves an account configured by user principal name' {
        $State.Accounts = @([pscustomobject]@{ ObjectId = $script:UserA; DisplayName = 'BG1'; Type = 'user' })
        $State.Status[$script:UserA] = 'Protected'

        Test-MtEntraEmergencyAccessHardDeletion -EmergencyAccessAccounts @(
            @{ UserPrincipalName = 'bg1@contoso.com' }
        ) | Should -BeTrue
        Should -Invoke -ModuleName Maester Get-MtEmergencyAccessAccount -Times 1 -Exactly
    }

    It 'checks a configured group and each user and nested group in it, once each' {
        $nestedGroup = 'dddddddd-4444-4444-4444-444444444444'
        $State.Members[$script:GroupId] = @(
            [pscustomobject]@{ id = $script:UserA; '@odata.type' = '#microsoft.graph.user' }
            [pscustomobject]@{ id = $nestedGroup; '@odata.type' = '#microsoft.graph.group' }
            [pscustomobject]@{ id = 'eeeeeeee-5555-5555-5555-555555555555'; '@odata.type' = '#microsoft.graph.device' }
        )
        # The nested group holds UserB and points back at the outer group: each group is read once.
        $State.Members[$nestedGroup] = @(
            [pscustomobject]@{ id = $script:UserB; '@odata.type' = '#microsoft.graph.user' }
            [pscustomobject]@{ id = $script:GroupId; '@odata.type' = '#microsoft.graph.group' }
        )
        $State.Status[$script:GroupId] = 'Protected'
        $State.Status[$script:UserA] = 'Protected'
        $State.Status[$nestedGroup] = 'Protected'
        $State.Status[$script:UserB] = 'Not protected'

        Test-MtEntraEmergencyAccessHardDeletion -EmergencyAccessAccounts @(
            @{ Id = $script:GroupId; Type = 'Group' }
            @{ Id = $script:UserA }
        ) | Should -BeFalse
        $State.Detail | Should -Match '1 of 4 emergency access object\(s\)'
        $State.Detail | Should -Match "User \| $($script:UserB) \|.*\| Not protected"
        Should -Invoke -ModuleName Maester Get-MtGroupMember -Times 2 -Exactly
        Should -Invoke -ModuleName Maester Get-MtEntraHardDeletionObjectStatus -Times 4 -Exactly
    }
}
