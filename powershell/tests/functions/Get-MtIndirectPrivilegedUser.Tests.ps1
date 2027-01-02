BeforeAll {
    Import-Module $PSScriptRoot/../../Maester.psd1 -Force
    . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
    Use-MtModuleFunction -Name Get-MtIndirectPrivilegedUser
    $script:fixtures = "$PSScriptRoot/../fixtures/graph-replay"
    $script:olivia = 'fa4efa4e-0000-4000-8000-000000000403'
    $script:sam = 'fa4efa4e-0000-4000-8000-000000000402'
    $script:pat = 'fa4efa4e-0000-4000-8000-000000000404'

    # Replays a copy of the exposed scenario with one fixture changed: its response body, or an error status.
    function script:Use-ChangedScenario {
        param([string] $FilePattern, [object] $Body, [int] $Status = 200)
        $root = Join-Path $TestDrive ([guid]::NewGuid())
        $null = New-Item -ItemType Directory -Path $root
        Copy-Item -Path (Join-Path $script:fixtures 'indirect-privilege-exposed') -Destination $root -Recurse
        $file = Get-ChildItem -Path (Join-Path $root 'indirect-privilege-exposed/graph') -Filter $FilePattern | Select-Object -First 1
        $fixture = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable
        $fixture.response.status = $Status
        $fixture.response.body = if ($Status -ge 400) { @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Insufficient privileges to complete the operation.' } } } else { $Body }
        $fixture | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $file.FullName
        $null = Enable-MtGraphFixture -Mode Replay -Path $root -Scenario indirect-privilege-exposed
    }
}

Describe 'Get-MtIndirectPrivilegedUser' -Tag 'Unit' {
    AfterEach { Disable-MtGraphFixture }

    It 'finds the owner of a privileged app, a role scoped to it and the owner of a privileged group' {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:fixtures -Scenario indirect-privilege-exposed
        $result = Get-MtIndirectPrivilegedUser

        @($result.Users.Keys | Sort-Object) | Should -Be @($script:sam, $script:olivia, $script:pat)
        $result.Users[$script:olivia].Paths.Kind | Should -Be 'AppOwner'
        $result.Users[$script:olivia].Summary | Should -Be 'Owner of HR Sync (RoleManagement.ReadWrite.Directory)'
        $result.Users[$script:sam].Paths.Kind | Should -Be 'ScopedAppRole'
        $result.Users[$script:sam].Summary | Should -Match 'Cloud Application Administrator \(Active\)'
        $result.Users[$script:pat].Paths.Kind | Should -Be 'GroupOwner'
        $result.Users[$script:pat].Summary | Should -Be 'Owner of group Tier 0 admins (Privileged Role Administrator)'
        $result.Complete | Should -BeTrue
        $result.EligibleGroupsChecked | Should -BeTrue
    }

    It 'leaves out users who hold a privileged role, and finds nobody when nothing is delegated' {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:fixtures -Scenario indirect-privilege-clean
        $result = Get-MtIndirectPrivilegedUser

        $result.Users.Count | Should -Be 0
        $result.Complete | Should -BeTrue
    }

    It 'leaves out emergency access accounts' {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:fixtures -Scenario indirect-privilege-exposed
        Mock -ModuleName Maester Get-MtEmergencyAccessAccount { [pscustomobject]@{ ObjectId = 'fa4efa4e-0000-4000-8000-000000000403'; Type = 'User' } }

        $result = Get-MtIndirectPrivilegedUser -EmergencyAccessAccounts @(@{ Id = $script:olivia; Type = 'User' })

        $result.Users.ContainsKey($script:olivia) | Should -BeFalse
        $result.Users.Count | Should -Be 2
    }

    It 'skips owners of an enterprise application whose credentials are locked' {
        # The HR Sync registration, read with its property lock.
        Use-ChangedScenario -FilePattern 'get_v1.0_applications_24691e61ca.json' -Body @{ value = @(@{ id = 'fa4efa4e-0000-4000-8000-000000000312'; displayName = 'HR Sync'; servicePrincipalLockConfiguration = @{ isEnabled = $true; credentialsWithUsageVerify = $true } }) }

        $result = Get-MtIndirectPrivilegedUser

        $result.Users.ContainsKey($script:olivia) | Should -BeFalse
        $result.Users.ContainsKey($script:sam) | Should -BeTrue
    }

    It 'reports an incomplete result when owners cannot be read' {
        Use-ChangedScenario -FilePattern 'get_v1.0_groups_*_owners_*.json' -Status 403

        $result = Get-MtIndirectPrivilegedUser

        $result.Complete | Should -BeFalse
        $result.Users.ContainsKey($script:pat) | Should -BeFalse
        $result.Users.ContainsKey($script:olivia) | Should -BeTrue
    }

    It 'marks PIM for Groups as unchecked when eligibility cannot be read' {
        Use-ChangedScenario -FilePattern 'get_v1.0_identitygovernance_*.json' -Status 403

        $result = Get-MtIndirectPrivilegedUser

        $result.EligibleGroupsChecked | Should -BeFalse
        $result.Complete | Should -BeTrue
    }
}
