# Backup-MtTenant against the backup-basic Graph fixture set, in replay: the real Invoke-MtGraphRequest, its batching,
# paging and cache, with no network. The engine seam is mocked, so no Maester.Engine.Backup types are needed.
BeforeAll {
    # The console view of Backup-MtTenant as in CI: lines, never the live dashboard, even when the tests run in a terminal.
    $script:OutputModeBefore = $env:MAESTER_OUTPUT_MODE
    $env:MAESTER_OUTPUT_MODE = 'Stream'
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:FixtureRoot = (Resolve-Path "$PSScriptRoot/../../fixtures/graph-replay").Path
    $script:CataloguePath = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue").Path
}

AfterAll {
    $env:MAESTER_OUTPUT_MODE = $script:OutputModeBefore
    $null = Disable-MtGraphFixture
}

Describe 'Backup-MtTenant in Graph replay (backup-basic)' {
    BeforeAll {
        Clear-MtGraphCache
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:FixtureRoot -Scenario 'backup-basic'

        $script:Written = [System.Collections.Generic.List[object]]::new()
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Enter-MtBackupStoreLock {
            $lock = [pscustomobject]@{}
            $lock | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }
            $lock
        }
        Mock -ModuleName Maester Write-MtBackupObject {
            $script:Written.Add([pscustomobject]@{ Type = $Type; Key = $Key; Name = $Name; Json = $ObjectJson; Object = ($ObjectJson | ConvertFrom-Json -AsHashtable) })
            [pscustomobject]@{ Key = $Key; Name = $Name; Sha256 = "sha-$Key"; ContentHash = "hash-$Key" }
        }
        Mock -ModuleName Maester Write-MtBackupManifest { $script:Manifest = $ManifestJson | ConvertFrom-Json; 'manifest.json' }
        Mock -ModuleName Maester Protect-MtBackupJson { $Json }
        Mock -ModuleName Maester Test-MtBackupSnapshot { $false }

        $script:Summary = Backup-MtTenant -Path (Join-Path $TestDrive 'store') -CataloguePath $script:CataloguePath
        $script:Status = Get-MtGraphFixtureStatus
    }

    It 'answers every request from the fixture set' {
        $missing = @($script:Status.Missing | ForEach-Object { "$($_.Key) ($($_.File))" }) -join '; '
        $script:Status.MissingCount | Should -Be 0 -Because "every request needs a fixture in backup-basic. Missing: $missing"
    }

    It 'backs up every object of the test catalogue, for the tenant of the fixture set' {
        $script:Summary.Status | Should -Be 'complete'
        $script:Summary.TenantId | Should -Be 'fa4efa4e-0000-4000-8000-000000000000'
        $script:Summary.Types | Should -Be 4
        $script:Summary.Objects | Should -Be 6
        $script:Summary.Gaps | Should -BeNullOrEmpty
        @($script:Manifest.types | ForEach-Object { "$($_.type)=$($_.count)" }) | Should -Be @(
            'entra/authorization-policy=1', 'entra/conditional-access-policy=2', 'entra/group=0', 'entra/named-location=1', 'intune/device-configuration=2')
    }

    It 'keeps the object as Graph sent it, with @odata.type and without @odata.context' {
        $location = ($script:Written | Where-Object Type -EQ 'entra/named-location').Object
        $location['@odata.type'] | Should -Be '#microsoft.graph.ipNamedLocation'
        $location.ContainsKey('@odata.context') | Should -BeFalse
        $location.ipRanges[0].cidrAddress | Should -Be '203.0.113.0/24'
        # The date keeps the text Graph sent, trailing zeros of the fraction included.
        ($script:Written | Where-Object Type -EQ 'entra/named-location').Json | Should -BeLike '*"modifiedDateTime":"2026-06-01T12:00:00.1200000Z"*'

        $policy = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000ca02').Object
        $policy.modifiedDateTime | Should -BeNullOrEmpty
        $policy.conditions.users.includeRoles | Should -Be @('62e90394-69f5-4237-9190-012177145e10')
    }

    It 'matches the batched assignments to their own device configuration' {
        $windows = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000d001').Object
        $ios = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000d002').Object
        @($windows.assignments).Count | Should -Be 1
        $windows.assignments[0].target.groupId | Should -Be 'fa4efa4e-0000-4000-8000-00000000a002'
        @($ios.assignments).Count | Should -Be 0
    }

    It 'stores the singleton with an empty key and its display name' {
        $authorization = $script:Written | Where-Object Type -EQ 'entra/authorization-policy'
        $authorization.Key | Should -Be ''
        $authorization.Name | Should -Be 'Authorization Policy'
    }

    It 'leaves the objects in the session cache as they were' {
        $cached = @(Invoke-MtGraphRequest -RelativeUri 'deviceManagement/deviceConfigurations' -ApiVersion beta)
        $cached.Count | Should -Be 2
        $cached[0].PSObject.Properties.Name | Should -Not -Contain 'assignments'
    }
}

Describe 'Backup-MtTenant -All in Graph replay (backup-basic)' {
    BeforeAll {
        Clear-MtGraphCache
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:FixtureRoot -Scenario 'backup-basic'

        $script:Written = [System.Collections.Generic.List[object]]::new()
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Enter-MtBackupStoreLock {
            $lock = [pscustomobject]@{}
            $lock | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }
            $lock
        }
        Mock -ModuleName Maester Write-MtBackupObject {
            $script:Written.Add([pscustomobject]@{ Type = $Type; Key = $Key; Name = $Name; Object = ($ObjectJson | ConvertFrom-Json -AsHashtable) })
            [pscustomobject]@{ Key = $Key; Name = $Name; Sha256 = "sha-$Key"; ContentHash = "hash-$Key" }
        }
        Mock -ModuleName Maester Write-MtBackupManifest { $script:Manifest = $ManifestJson | ConvertFrom-Json; 'manifest.json' }
        Mock -ModuleName Maester Protect-MtBackupJson { $Json }
        Mock -ModuleName Maester Test-MtBackupSnapshot { $false }

        $script:Summary = Backup-MtTenant -Path (Join-Path $TestDrive 'store') -CataloguePath $script:CataloguePath -All
        $script:Status = Get-MtGraphFixtureStatus
    }

    It 'answers every request, the second page of a group''s members included, from the fixture set' {
        $missing = @($script:Status.Missing | ForEach-Object { "$($_.Key) ($($_.File))" }) -join '; '
        $script:Status.MissingCount | Should -Be 0 -Because "every request needs a fixture in backup-basic. Missing: $missing"
    }

    It 'backs up the groups of the directory tier with the configuration' {
        $script:Summary.Status | Should -Be 'complete'
        $script:Summary.Types | Should -Be 5
        $script:Summary.Objects | Should -Be 8
        $script:Manifest.selection.all | Should -BeTrue
        ($script:Manifest.types | Where-Object type -EQ 'entra/group').count | Should -Be 2
    }

    It 'stores every member of a group whose members come in two pages, as sorted ids' {
        $staff = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000a001').Object
        $staff.members | Should -Be @('fa4efa4e-0000-4000-8000-000000000c01', 'fa4efa4e-0000-4000-8000-000000000c02', 'fa4efa4e-0000-4000-8000-000000000c03')
        $staff.owners | Should -Be @('fa4efa4e-0000-4000-8000-000000000c01')
        $admins = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000a002').Object
        $admins.members | Should -Be @('fa4efa4e-0000-4000-8000-000000000c01')
        $admins.owners.Count | Should -Be 0
    }
}

Describe 'Read-MtBackupType with readEach in Graph replay (backup-read-each)' {
    BeforeAll {
        Clear-MtGraphCache
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:FixtureRoot -Scenario 'backup-read-each'
        # The shipped catalogue entry, so the test follows what Backup-MtTenant reads.
        $entryPath = (Resolve-Path "$PSScriptRoot/../../../assets/backup/catalogue/entra/identity-governance-lifecycle-workflow.json").Path
        $entry = Get-Content -LiteralPath $entryPath -Raw | ConvertFrom-Json
        $script:Read = InModuleScope Maester -Parameters @{ Entry = $entry } { param($Entry) Read-MtBackupType -Entry $Entry }
        $script:Status = Get-MtGraphFixtureStatus
    }

    AfterAll {
        $null = Disable-MtGraphFixture
    }

    It 'answers every request from the fixture set' {
        $missing = @($script:Status.Missing | ForEach-Object { "$($_.Key) ($($_.File))" }) -join '; '
        $script:Status.MissingCount | Should -Be 0 -Because "every request needs a fixture in backup-read-each. Missing: $missing"
    }

    It 'stores the tasks and executionConditions that only the read by id returns' {
        $onboard = $script:Read.Objects | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000a001'
        $onboard | Should -Not -BeNullOrEmpty
        $value = $onboard.Value.ToJsonString() | ConvertFrom-Json -AsHashtable
        $value.ContainsKey('@odata.context') | Should -BeFalse
        $value.executionConditions.trigger.timeBasedAttribute | Should -Be 'employeeHireDate'
        $value.executionConditions.scope.rule | Should -Be "(department eq 'Marketing')"
        @($value.tasks).Count | Should -Be 2
        $value.tasks[1].arguments[0].value | Should -Be 'fa4efa4e-0000-4000-8000-00000000c001'
    }

    It 'leaves out the workflow whose read answers 404, with no gap' {
        @($script:Read.Objects.Key) | Should -Not -Contain 'fa4efa4e-0000-4000-8000-00000000a002'
        @($script:Read.Gaps.key) | Should -Not -Contain 'fa4efa4e-0000-4000-8000-00000000a002'
    }

    It 'keeps a refused workflow as the list returned it, with a gap, though its message holds 404' {
        $script:Read.Status | Should -Be 'partial'
        $refused = $script:Read.Objects | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-000000000404'
        $refused | Should -Not -BeNullOrEmpty
        $refused.Value.ContainsKey('tasks') | Should -BeFalse
        @($script:Read.Gaps).Count | Should -Be 1
        $script:Read.Gaps[0].key | Should -Be 'fa4efa4e-0000-4000-8000-000000000404'
        $script:Read.Gaps[0].reason | Should -Be 'forbidden'
    }
}

Describe 'Read-MtBackupType stores content the list leaves out, in Graph replay (backup-full-content)' {
    BeforeAll {
        Clear-MtGraphCache
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:FixtureRoot -Scenario 'backup-full-content'
    }

    AfterAll {
        $null = Disable-MtGraphFixture
    }

    # The shipped catalogue entries, so the test follows what Backup-MtTenant reads.
    It 'stores <Property> of <Type>' -ForEach @(
        @{ Type = 'intune/device-health-script'; Property = 'detectionScriptContent'; Text = 'exit 1' }
        @{ Type = 'intune/device-health-script'; Property = 'remediationScriptContent'; Text = 'exit 0' }
        @{ Type = 'intune/device-configuration-platform-script-windows'; Property = 'scriptContent'; Text = 'Write-Output 1' }
        @{ Type = 'intune/device-configuration-platform-script-macos'; Property = 'scriptContent'; Text = 'echo 1' }
        @{ Type = 'intune/device-compliance-script'; Property = 'detectionScriptContent'; Text = 'exit 2' }
        @{ Type = 'intune/hardware-configuration'; Property = 'configurationFileContent'; Text = '[cctk]' }
    ) {
        $read = InModuleScope Maester -Parameters @{ Type = $Type } { param($Type) Read-MtBackupType -Entry (Get-MtBackupCatalogue -Type $Type) }
        @($read.Gaps).Count | Should -Be 0
        @($read.Objects).Count | Should -Be 1
        $value = $read.Objects[0].Value.ToJsonString() | ConvertFrom-Json -AsHashtable
        [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String([string]$value[$Property])) | Should -Be $Text
    }

    It 'stores the approver groups of a Multi Admin Approval policy' {
        $read = InModuleScope Maester { Read-MtBackupType -Entry (Get-MtBackupCatalogue -Type 'intune/multi-admin-approval-policy') }
        $value = $read.Objects[0].Value.ToJsonString() | ConvertFrom-Json -AsHashtable
        $value.approverGroupIds | Should -Be @('fa4efa4e-0000-4000-8000-0000000000c1')
    }

    It 'stores the apps of an app protection policy' {
        $read = InModuleScope Maester { Read-MtBackupType -Entry (Get-MtBackupCatalogue -Type 'intune/app-protection-policy-ios') }
        @($read.Gaps).Count | Should -Be 0
        $value = $read.Objects[0].Value.ToJsonString() | ConvertFrom-Json -AsHashtable
        $value.apps[0].mobileAppIdentifier.bundleId | Should -Be 'com.contoso.app'
    }

    It 'stores the messages of a notification template' {
        $read = InModuleScope Maester { Read-MtBackupType -Entry (Get-MtBackupCatalogue -Type 'intune/device-compliance-notification-message-template') }
        @($read.Gaps).Count | Should -Be 0
        $value = $read.Objects[0].Value.ToJsonString() | ConvertFrom-Json -AsHashtable
        $value.localizedNotificationMessages[0].messageTemplate | Should -Be 'Update your device'
    }

    It 'has Find-MtBackupMissingContent.ps1 report every property that only a read by id returns' {
        $script = (Resolve-Path "$PSScriptRoot/../../../../build/backup/Find-MtBackupMissingContent.ps1").Path
        $types = 'intune/device-health-script', 'intune/device-configuration-platform-script-*', 'intune/device-compliance-script', 'intune/hardware-configuration', 'intune/multi-admin-approval-policy'
        @(& $script -Type $types -IncludeReadEach | ForEach-Object { "$($_.Type) $($_.Property)" } | Sort-Object) | Should -Be @(
            'intune/device-compliance-script detectionScriptContent'
            'intune/device-configuration-platform-script-macos scriptContent'
            'intune/device-configuration-platform-script-windows scriptContent'
            'intune/device-health-script detectionScriptContent'
            'intune/device-health-script remediationScriptContent'
            'intune/hardware-configuration configurationFileContent'
            'intune/multi-admin-approval-policy approverGroupIds'
        )
        @(& $script -Type $types).Count | Should -Be 0 -Because 'the catalogue reads each of these types by id'
    }
}
