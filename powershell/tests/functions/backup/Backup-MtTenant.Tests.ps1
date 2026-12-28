# Backup-MtTenant with the engine seam mocked: no Maester.Engine.Backup types are needed. Graph is answered by
# mocks of Invoke-MtGraphRequest, so each test sets exactly the responses and errors it is about.
BeforeAll {
    # The console view of Backup-MtTenant as in CI: lines, never the live dashboard, even when the tests run in a terminal.
    $script:OutputModeBefore = $env:MAESTER_OUTPUT_MODE
    $env:MAESTER_OUTPUT_MODE = 'Stream'
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:CataloguePath = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue").Path
    $script:TenantId = 'fa4efa4e-0000-4000-8000-000000000000'

    function script:New-TestGraphError {
        param([int] $Status, [string] $Code, [string] $Message)
        $body = @{ error = @{ code = $Code; message = $Message } } | ConvertTo-Json -Compress
        & (Get-Module Maester) { param($s, $b) New-MtGraphFixtureError -Status $s -Body $b -Method GET -Uri 'https://graph.microsoft.com/beta/x' } $Status $body
    }
}

AfterAll {
    $env:MAESTER_OUTPUT_MODE = $script:OutputModeBefore
}

Describe 'Backup-MtTenant' {
    BeforeEach {
        $script:Written = [System.Collections.Generic.List[object]]::new()
        $script:Manifest = $null
        $script:LockReleased = $false
        $script:Responses = @{
            'beta|identity/conditionalAccess/policies' = @(
                # JSON text, as Invoke-MtGraphRequest -OutputType Json returns it: a date with trailing zeros in its
                # fraction, and a displayName that only looks like a date.
                '{"@odata.context":"ctx","id":"fa4efa4e-0000-4000-8000-00000000ca02","displayName":"2026-01-01","modifiedDateTime":"2026-01-01T00:00:00.1200000Z"}'
                [pscustomobject]@{ '@odata.context' = 'ctx'; id = 'fa4efa4e-0000-4000-8000-00000000ca01'; displayName = 'First' }
            )
            'v1.0|identity/conditionalAccess/namedLocations' = @([pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-00000000b001'; displayName = 'Offices' })
            # A singleton with a value property of its own, which must be stored whole.
            'beta|policies/authorizationPolicy' = '{"@odata.context":"https://graph.microsoft.com/beta/$metadata#policies/authorizationPolicy/$entity","id":"authorizationPolicy","displayName":"Authorization Policy","allowInvitesFrom":"everyone","value":[{"name":"x"}]}'
            'beta|deviceManagement/deviceConfigurations' = @(
                [pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-00000000d001'; displayName = 'Windows' }
                [pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-00000000d002'; displayName = 'iOS' }
            )
            'beta|deviceManagement/deviceConfigurations/fa4efa4e-0000-4000-8000-00000000d001/assignments' = @([pscustomobject]@{ id = 'a1'; target = [pscustomobject]@{ groupId = 'fa4efa4e-0000-4000-8000-00000000a002' } })
            'beta|deviceManagement/deviceConfigurations/fa4efa4e-0000-4000-8000-00000000d002/assignments' = @()
            # The directory tier (entra/group in the test catalogue, category Groups): read only with -All or -Type Groups.
            'v1.0|groups' = @(
                [pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-00000000a001'; displayName = 'All staff'; securityEnabled = $true }
                [pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-00000000a002'; displayName = 'Device admins'; securityEnabled = $true }
            )
            'v1.0|groups/fa4efa4e-0000-4000-8000-00000000a001/members' = @(
                [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'fa4efa4e-0000-4000-8000-000000000c03' }
                [pscustomobject]@{ '@odata.type' = '#microsoft.graph.user'; id = 'fa4efa4e-0000-4000-8000-000000000c01' }
            )
            'v1.0|groups/fa4efa4e-0000-4000-8000-00000000a002/members' = @()
            'v1.0|groups/fa4efa4e-0000-4000-8000-00000000a001/owners' = @([pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000000c01' })
            'v1.0|groups/fa4efa4e-0000-4000-8000-00000000a002/owners' = @()
        }
        $script:GraphCalls = [System.Collections.Generic.List[object]]::new()

        Mock -ModuleName Maester Test-MtConnection { $true }
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000' } }
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        $script:LockTaken = $false
        Mock -ModuleName Maester Test-MtBackupSnapshot { $false }
        Mock -ModuleName Maester Enter-MtBackupStoreLock {
            $script:LockTaken = $true
            $lock = [pscustomobject]@{}
            $lock | Add-Member -MemberType ScriptMethod -Name Dispose -Value { $script:LockReleased = $true }
            $lock
        }
        Mock -ModuleName Maester Write-MtBackupObject {
            $script:Written.Add([pscustomobject]@{ Type = $Type; Key = $Key; Name = $Name; Json = $ObjectJson; Volatile = $VolatileProperty; ApiVersion = $ApiVersion; Source = $Source; LockReleased = $script:LockReleased })
            [pscustomobject]@{ Key = $Key; Name = $Name; Sha256 = "sha-$Key"; ContentHash = "hash-$Key" }
        }
        Mock -ModuleName Maester Write-MtBackupManifest { $script:Manifest = $ManifestJson | ConvertFrom-Json; $script:ManifestLockReleased = $script:LockReleased; '/store/snapshots/x.json' }
        Mock -ModuleName Maester Protect-MtBackupJson { $Json }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            foreach ($uri in $RelativeUri) {
                $script:GraphCalls.Add([pscustomobject]@{ Uri = $uri; Count = $RelativeUri.Count; ApiVersion = $ApiVersion; Query = $QueryParameters; Filter = $Filter; ConsistencyLevel = $ConsistencyLevel })
            }
            if ($RelativeUri.Count -gt 1) { return }
            $key = "$ApiVersion|$($RelativeUri[0])"
            if (-not $script:Responses.ContainsKey($key)) { throw "No mock response for $key" }
            $response = $script:Responses[$key]
            if ($response -is [System.Management.Automation.ErrorRecord]) { throw $response }
            # Invoke-MtGraphRequest -OutputType Json returns the JSON text of each object.
            foreach ($item in @($response)) { if ($item -is [string]) { $item } else { ConvertTo-Json -InputObject $item -Depth 20 -Compress } }
        }
    }

    It 'writes every object of every enabled type, then the manifest, inside the lock' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath

        $summary.Status | Should -Be 'complete'
        $summary.Types | Should -Be 4
        $summary.Objects | Should -Be 6
        $summary.Gaps | Should -BeNullOrEmpty
        $summary.TenantId | Should -Be $script:TenantId
        $summary.SnapshotId | Should -Match "^\d{8}T\d{6}Z_$($script:TenantId)$"
        $summary.Path | Should -Be $TestDrive
        $summary.ManifestPath | Should -Be '/store/snapshots/x.json'

        $script:Written.Count | Should -Be 6
        $script:Written.LockReleased | Should -Not -Contain $true
        $script:ManifestLockReleased | Should -BeFalse
        $script:LockReleased | Should -BeTrue
        Should -Invoke -ModuleName Maester Enter-MtBackupStoreLock -Times 1 -Exactly -ParameterFilter { $TenantId -eq 'fa4efa4e-0000-4000-8000-000000000000' }
    }

    It 'gives each backup event to -OnEvent, ending with backup.finished, and leaves no run events behind' {
        $events = [System.Collections.Generic.List[object]]::new()
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -ConsoleView None -OnEvent { param($e) $events.Add($e) }.GetNewClosure()

        $summary.Status | Should -Be 'complete'
        $types = @($events | Where-Object { $_.type -like 'backup.*' } | ForEach-Object type)
        $types[0] | Should -Be 'backup.started'
        $types[-1] | Should -Be 'backup.finished'
        @($types | Where-Object { $_ -eq 'backup.type.started' }).Count | Should -Be 4
        @($types | Where-Object { $_ -eq 'backup.type.finished' }).Count | Should -Be 4
        $finished = $events | Where-Object type -EQ 'backup.finished'
        $finished.completed | Should -BeTrue
        $finished.objects | Should -Be 6
        $finished.snapshotId | Should -Be $summary.SnapshotId
        @($events.seq) | Should -Be (1..$events.Count)
        & (Get-Module Maester) { $null -eq $__MtSession.RunEvents } | Should -BeTrue
    }

    It 'sends backup.finished with completed false when the backup fails, and warns once when -OnEvent throws' {
        $script:Responses['beta|deviceManagement/deviceConfigurations'] = New-TestGraphError -Status 500 -Code 'x' -Message 'y'
        Mock -ModuleName Maester Write-MtBackupManifest { throw 'disk full' }
        $events = [System.Collections.Generic.List[object]]::new()
        { Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -ConsoleView None -OnEvent { param($e) $events.Add($e) }.GetNewClosure() } | Should -Throw '*disk full*'
        ($events | Where-Object type -EQ 'backup.finished').completed | Should -BeFalse
        & (Get-Module Maester) { $null -eq $__MtSession.RunEvents } | Should -BeTrue

        Mock -ModuleName Maester Write-MtBackupManifest { '/store/snapshots/x.json' }
        $warnings = @()
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -ConsoleView None -OnEvent { throw 'broken' } -WarningVariable warnings -WarningAction SilentlyContinue
        $summary | Should -Not -BeNullOrEmpty
        @($warnings | Where-Object { "$_" -like '*-OnEvent script block failed*' }).Count | Should -Be 1
        & (Get-Module Maester) { $null -eq $__MtSession.RunEvents } | Should -BeTrue
    }

    It 'writes a manifest in the contract''s shape, with types and objects sorted' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath
        $m = $script:Manifest
        $m.formatVersion | Should -Be '1.0.0'
        $m.tenantId | Should -Be $script:TenantId
        $m.status | Should -Be 'complete'
        $m.snapshotId | Should -Match '^\d{8}T\d{6}Z_'
        [string]$m.maesterVersion | Should -Not -BeNullOrEmpty
        @($m.types.type) | Should -Be @('entra/authorization-policy', 'entra/conditional-access-policy', 'entra/group', 'entra/named-location', 'intune/device-configuration')
        $ca = $m.types | Where-Object type -EQ 'entra/conditional-access-policy'
        $ca.status | Should -Be 'complete'
        $ca.count | Should -Be 2
        @($ca.objects.key) | Should -Be @('fa4efa4e-0000-4000-8000-00000000ca01', 'fa4efa4e-0000-4000-8000-00000000ca02')
        $ca.objects[0].sha256 | Should -Be 'sha-fa4efa4e-0000-4000-8000-00000000ca01'
        $ca.objects[0].contentHash | Should -Be 'hash-fa4efa4e-0000-4000-8000-00000000ca01'
        $ca.objects[0].name | Should -Be 'First'
        @($m.gaps).Count | Should -Be 0
    }

    It 'stores the object as Graph wrote it, without @odata.context, and passes the catalogue''s volatile properties' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type 'entra/conditional-access-policy'
        $second = $script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000ca02'
        $second.Json | Should -Not -Match '@odata.context'
        $second.Json | Should -BeLike '*"modifiedDateTime":"2026-01-01T00:00:00.1200000Z"*'
        $second.Json | Should -BeLike '*"displayName":"2026-01-01"*'
        $second.Name | Should -BeExactly '2026-01-01'
        $second.Volatile | Should -Be @('modifiedDateTime')
        $second.ApiVersion | Should -Be 'beta'
        $second.Source | Should -Be '/identity/conditionalAccess/policies'
    }

    It 'stores a singleton as one object with an empty key' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type 'entra/authorization-policy'
        $script:Written.Count | Should -Be 1
        $script:Written[0].Key | Should -Be ''
        $script:Written[0].Name | Should -Be 'Authorization Policy'
        $singleton = $script:Written[0].Json | ConvertFrom-Json -AsHashtable
        $singleton.allowInvitesFrom | Should -Be 'everyone'
        $singleton.value[0].name | Should -Be 'x'
        $singleton.ContainsKey('@odata.context') | Should -BeFalse
    }

    It 'merges each child under its property, matched to its own parent' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Service intune
        $windows = $script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000d001'
        $ios = $script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000d002'
        $windowsObject = $windows.Json | ConvertFrom-Json -AsHashtable
        $iosObject = $ios.Json | ConvertFrom-Json -AsHashtable
        $windowsObject.assignments.Count | Should -Be 1
        $windowsObject.assignments[0].target.groupId | Should -Be 'fa4efa4e-0000-4000-8000-00000000a002'
        $iosObject.ContainsKey('assignments') | Should -BeTrue
        $iosObject.assignments.Count | Should -Be 0
    }

    It 'sends the child reads of all parents in one batch before reading each one from the cache' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Service intune
        $batched = @($script:GraphCalls | Where-Object { $_.Count -gt 1 })
        $batched.Count | Should -Be 2
        @($batched.Uri) | Should -Contain 'deviceManagement/deviceConfigurations/fa4efa4e-0000-4000-8000-00000000d001/assignments'
    }

    It 'never bypasses the session cache' {
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0 -ParameterFilter { $DisableCache }
        # Every read asks for the JSON text Graph sent, the batch that fills the cache for the children included.
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0 -ParameterFilter { $OutputType -ne 'Json' }
    }

    It 'filters by -Type and -Service and records the other types as skipped' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Service entra -Type 'entra/named-*'
        $summary.Types | Should -Be 1
        @($script:Written.Type | Select-Object -Unique) | Should -Be @('entra/named-location')
        $skipped = @($script:Manifest.types | Where-Object status -EQ 'skipped')
        $skipped.Count | Should -Be 4
        $skipped[0].count | Should -Be 0
        $script:Manifest.status | Should -Be 'complete'
    }

    It 'skips the directory tier with no options, reads none of it, and lists it as skipped' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath

        $summary.Selection | Should -Be 'Config'
        $summary.CloudUsersAndGroupsOnly | Should -BeFalse
        $summary.Types | Should -Be 4
        $script:Manifest.selection.all | Should -BeFalse
        $script:Manifest.selection.type | Should -BeNullOrEmpty
        @($script:Manifest.selection.categories) | Should -BeNullOrEmpty
        $script:Manifest.selection.cloudUsersAndGroupsOnly | Should -BeFalse
        $script:Manifest.PSObject.Properties.Name | Should -Not -Contain 'includeDirectory'
        $group = $script:Manifest.types | Where-Object type -EQ 'entra/group'
        $group.status | Should -Be 'skipped'
        $group.count | Should -Be 0
        @($script:GraphCalls | Where-Object { $_.Uri -like 'groups*' }) | Should -BeNullOrEmpty
        $script:Manifest.status | Should -Be 'complete'
    }

    It 'reads the directory tier with -All: the list paged at $top, members and owners as sorted ids' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -All

        $summary.Selection | Should -Be 'All'
        $summary.Types | Should -Be 5
        $summary.Objects | Should -Be 8
        $summary.Status | Should -Be 'complete'
        $script:Manifest.selection.all | Should -BeTrue
        @($script:Manifest.selection.categories) | Should -Be @('Groups')
        ($script:Manifest.types | Where-Object type -EQ 'entra/group').PSObject.Properties.Name | Should -Not -Contain 'scope'
        ($script:Manifest.types | Where-Object type -EQ 'entra/group').status | Should -Be 'complete'
        @($script:Manifest.types | Where-Object status -EQ 'skipped') | Should -BeNullOrEmpty

        $list = @($script:GraphCalls | Where-Object Uri -EQ 'groups')
        $list.Count | Should -Be 1
        $list[0].Query['$top'] | Should -Be '999'
        # The child reads are batched across the groups, then each is read on its own, at the child's page size.
        @($script:GraphCalls | Where-Object { $_.Uri -like 'groups/*/members' -and $_.Count -gt 1 }).Count | Should -Be 2
        # (groups/$count is the total of the progress, Get-MtBackupTypeCount: not a page of the read.)
        @($script:GraphCalls | Where-Object { $_.Uri -like 'groups/*' -and $_.Uri -ne 'groups/$count' } | ForEach-Object { $_.Query['$top'] } | Select-Object -Unique) | Should -Be @('999')
        @($script:GraphCalls | Where-Object { $_.Uri -eq 'groups/$count' -and $_.ConsistencyLevel -eq 'eventual' }).Count | Should -Be 1

        $staff = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000a001').Json | ConvertFrom-Json -AsHashtable
        $staff.members | Should -Be @('fa4efa4e-0000-4000-8000-000000000c01', 'fa4efa4e-0000-4000-8000-000000000c03')
        $staff.owners | Should -Be @('fa4efa4e-0000-4000-8000-000000000c01')
        $admins = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000a002').Json | ConvertFrom-Json -AsHashtable
        $admins.members.Count | Should -Be 0
        $admins.owners.Count | Should -Be 0
        # Relationships are stored on the owning side only: no reverse edge is ever read.
        @($script:GraphCalls | Where-Object { $_.Uri -match 'memberOf|ownedObjects|transitive' }) | Should -BeNullOrEmpty
    }

    It 'reads a large data set that -Type names by its category, without -All and without the configuration' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type Groups

        $summary.Types | Should -Be 1
        $summary.Selection | Should -Be 'Groups'
        @($script:Written.Type | Select-Object -Unique) | Should -Be @('entra/group')
        @($script:Manifest.types | Where-Object status -EQ 'skipped').Count | Should -Be 4
        @($script:Manifest.selection.type) | Should -Be @('Groups')
        @($script:Manifest.selection.categories) | Should -Be @('Groups')
    }

    It 'matches a category name in any case' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type groups
        @($script:Written.Type | Select-Object -Unique) | Should -Be @('entra/group')
        @($script:Manifest.selection.categories) | Should -Be @('Groups')
        $summary.Types | Should -Be 1
    }

    It 'reads a large data set that -Type names by its exact type, without -All' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type 'entra/group', 'entra/named-location'
        $summary.Types | Should -Be 2
        @($script:Written.Type | Sort-Object -Unique) | Should -Be @('entra/group', 'entra/named-location')
        @($script:Manifest.selection.categories) | Should -Be @('Groups')
    }

    It 'reads every config-tier type and the large data set with -Type Config, Groups' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type Config, Groups
        $summary.Types | Should -Be 5
        $summary.Selection | Should -Be 'Config, Groups'
        @($script:Manifest.types | Where-Object status -EQ 'skipped') | Should -BeNullOrEmpty
    }

    It 'reads every config-tier type and no large data set with -Type Config' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type Config -Service entra
        $summary.Types | Should -Be 3
        $summary.Selection | Should -Be 'Config; service entra'
        ($script:Manifest.types | Where-Object type -EQ 'entra/group').status | Should -Be 'skipped'
        ($script:Manifest.types | Where-Object type -EQ 'intune/device-configuration').status | Should -Be 'skipped'
    }

    It 'does not read a large data set that only a wildcard matches, and warns when nothing else matches' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type 'entra/*'
        $summary.Types | Should -Be 3
        ($script:Manifest.types | Where-Object type -EQ 'entra/group').status | Should -Be 'skipped'

        $result = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type 'entra/gr*' -WarningVariable warnings -WarningAction SilentlyContinue
        $result | Should -BeNullOrEmpty
        ($warnings | Out-String) | Should -BeLike '*wildcard does not select*-All*'
    }

    It 'refuses a category it does not know, and lists the ones it does' {
        { Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type Config, Userz } | Should -Throw "*'Userz' is not a backup category*(Config, Groups)*"
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0
    }

    It 'refuses -All with -Type' {
        { Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -All -Type Groups } | Should -Throw '*Parameter set cannot be resolved*'
    }

    It 'leaves out the synced groups in Graph with -CloudUsersAndGroupsOnly, and records the scope' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type Config, Groups -CloudUsersAndGroupsOnly

        $summary.CloudUsersAndGroupsOnly | Should -BeTrue
        $list = @($script:GraphCalls | Where-Object Uri -EQ 'groups')
        $list.Count | Should -Be 1
        # An advanced query: Graph needs ConsistencyLevel: eventual and $count=true for ne on directory objects.
        $list[0].Filter | Should -Be 'onPremisesSyncEnabled ne true'
        $list[0].ConsistencyLevel | Should -Be 'eventual'
        $list[0].Query['$count'] | Should -Be 'true'
        $list[0].Query['$top'] | Should -Be '999'
        # Only the groups and users get it: the configuration is read as before.
        @($script:GraphCalls | Where-Object { $_.Uri -notlike 'groups*' -and $_.Filter }) | Should -BeNullOrEmpty

        $script:Manifest.selection.cloudUsersAndGroupsOnly | Should -BeTrue
        ($script:Manifest.types | Where-Object type -EQ 'entra/group').scope | Should -Be 'cloudOnly'
        ($script:Manifest.types | Where-Object type -EQ 'entra/named-location').PSObject.Properties.Name | Should -Not -Contain 'scope'
    }

    It 'leaves out the synced users after the read when the catalogue says so (cloudOnly.property)' {
        $catalogue = Join-Path $TestDrive 'user-catalogue'
        $null = New-Item -Path (Join-Path $catalogue 'entra') -ItemType Directory -Force
        $user = Get-Content (Join-Path $script:CataloguePath 'entra/group.json') -Raw | ConvertFrom-Json
        $user.type = 'entra/user'; $user.displayName = 'User'; $user.category = 'Users'; $user.name = 'userPrincipalName'
        $user.source.path = '/users'
        $user.source.select = @('id', 'userPrincipalName', 'onPremisesSyncEnabled')
        $user.source.expand = @('manager($select=id)')
        $user.source.cloudOnly = [pscustomobject]@{ property = 'onPremisesSyncEnabled' }
        $user.children = @()
        $user | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $catalogue 'entra/user.json')
        $script:Responses['v1.0|users'] = @(
            [pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000000c01'; userPrincipalName = 'cloud@contoso.onmicrosoft.com'; onPremisesSyncEnabled = $null }
            [pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000000c02'; userPrincipalName = 'synced@contoso.com'; onPremisesSyncEnabled = $true }
            [pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000000c03'; userPrincipalName = 'was-synced@contoso.com'; onPremisesSyncEnabled = $false }
        )

        $summary = Backup-MtTenant -Path (Join-Path $TestDrive 'user-store') -CataloguePath $catalogue -Type Users -CloudUsersAndGroupsOnly
        $summary.Objects | Should -Be 2
        @($script:Written.Key) | Should -Be @('fa4efa4e-0000-4000-8000-000000000c01', 'fa4efa4e-0000-4000-8000-000000000c03')
        # Graph cannot filter a read that expands the manager: the users' read itself is not filtered.
        $list = @($script:GraphCalls | Where-Object Uri -EQ 'users')
        $list[0].Filter | Should -BeNullOrEmpty
        $list[0].Query['$expand'] | Should -Be 'manager($select=id)'
        ($script:Manifest.types | Where-Object type -EQ 'entra/user').scope | Should -Be 'cloudOnly'

        $script:Written.Clear()
        $summary = Backup-MtTenant -Path (Join-Path $TestDrive 'user-store') -CataloguePath $catalogue -Type Users
        $summary.Objects | Should -Be 3
    }

    It 'warns that -CloudUsersAndGroupsOnly does nothing when the run reads no users or groups' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -CloudUsersAndGroupsOnly -WarningVariable warnings -WarningAction SilentlyContinue
        $summary.Types | Should -Be 4
        ($warnings | Out-String) | Should -BeLike '*-CloudUsersAndGroupsOnly applies to users and groups*'
        $script:Manifest.selection.cloudUsersAndGroupsOnly | Should -BeTrue
        @($script:Manifest.types | Where-Object { $_.scope }) | Should -BeNullOrEmpty
    }

    It 'refuses a type the catalogue does not have' {
        { Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type 'entra/nothing' } | Should -Throw '*no type*'
    }

    It 'records a 403 on a type as a forbidden gap and carries on' {
        $script:Responses['v1.0|identity/conditionalAccess/namedLocations'] = New-TestGraphError -Status 403 -Code 'Authorization_RequestDenied' -Message 'Insufficient privileges to complete the operation.'
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath

        $summary.Status | Should -Be 'partial'
        $summary.Objects | Should -Be 5
        $summary.Gaps.Count | Should -Be 1
        $summary.Gaps[0].type | Should -Be 'entra/named-location'
        $summary.Gaps[0].reason | Should -Be 'forbidden'
        $summary.Gaps[0].key | Should -BeNullOrEmpty
        $summary.Gaps[0].detail | Should -Match '403'
        ($script:Manifest.types | Where-Object type -EQ 'entra/named-location').status | Should -Be 'forbidden'
        @($script:Manifest.gaps).Count | Should -Be 1
    }

    It 'records a licence error as notLicensed, which leaves the snapshot complete' {
        $script:Responses['beta|deviceManagement/deviceConfigurations'] = New-TestGraphError -Status 400 -Code 'BadRequest' -Message 'Request not applicable to target tenant.'
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath
        ($script:Manifest.types | Where-Object type -EQ 'intune/device-configuration').status | Should -Be 'notLicensed'
        $summary.Gaps[0].reason | Should -Be 'notLicensed'
        $summary.Status | Should -Be 'complete'
    }

    It 'records a failed child read as a gap on its parent, keeps the object, and marks the type partial' {
        $script:Responses['beta|deviceManagement/deviceConfigurations/fa4efa4e-0000-4000-8000-00000000d002/assignments'] = New-TestGraphError -Status 403 -Code 'Forbidden' -Message 'No access.'
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Service intune

        $summary.Status | Should -Be 'partial'
        ($script:Manifest.types | Where-Object type -EQ 'intune/device-configuration').status | Should -Be 'partial'
        $summary.Gaps.Count | Should -Be 1
        $summary.Gaps[0].key | Should -Be 'fa4efa4e-0000-4000-8000-00000000d002'
        $summary.Gaps[0].detail | Should -Match '^assignments: 403'
        $script:Written.Count | Should -Be 2
        (($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000d002').Json | ConvertFrom-Json -AsHashtable).ContainsKey('assignments') | Should -BeFalse
    }

    It 'stores an empty value for a child error the catalogue lists in ignoreErrors' {
        $catalogue = Join-Path $TestDrive 'catalogue'
        Copy-Item -Path $script:CataloguePath -Destination $catalogue -Recurse
        $file = Join-Path $catalogue 'intune/device-configuration.json'
        $entry = Get-Content $file -Raw | ConvertFrom-Json
        $entry.children[0].ignoreErrors = @('ResourceNotFound')
        $entry | ConvertTo-Json -Depth 10 | Set-Content $file
        $script:Responses['beta|deviceManagement/deviceConfigurations/fa4efa4e-0000-4000-8000-00000000d002/assignments'] = New-TestGraphError -Status 404 -Code 'ResourceNotFound' -Message 'Not found.'

        $summary = Backup-MtTenant -Path (Join-Path $TestDrive 'store') -CataloguePath $catalogue -Service intune
        $summary.Status | Should -Be 'complete'
        $summary.Gaps | Should -BeNullOrEmpty
        $ios = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000d002').Json | ConvertFrom-Json -AsHashtable
        $ios.assignments.Count | Should -Be 0
    }

    It 'records a type whose read fails with an error its source lists in ignoreErrors as complete and empty' {
        $catalogue = Join-Path $TestDrive 'catalogue-source-ignore'
        Copy-Item -Path $script:CataloguePath -Destination $catalogue -Recurse
        $file = Join-Path $catalogue 'entra/named-location.json'
        $entry = Get-Content $file -Raw | ConvertFrom-Json
        $entry.source | Add-Member -NotePropertyName ignoreErrors -NotePropertyValue @('404 NotFound')
        $entry | ConvertTo-Json -Depth 10 | Set-Content $file
        $script:Responses['v1.0|identity/conditionalAccess/namedLocations'] = New-TestGraphError -Status 404 -Code 'NotFound' -Message 'Not set up.'

        $summary = Backup-MtTenant -Path (Join-Path $TestDrive 'store') -CataloguePath $catalogue -Type 'entra/named-location'
        $summary.Status | Should -Be 'complete'
        $summary.Gaps | Should -BeNullOrEmpty
        $record = $script:Manifest.types | Where-Object type -EQ 'entra/named-location'
        $record.status | Should -Be 'complete'
        $record.count | Should -Be 0
    }

    It 'stores only the sorted ids of an ids child' {
        $catalogue = Join-Path $TestDrive 'catalogue-ids'
        Copy-Item -Path $script:CataloguePath -Destination $catalogue -Recurse
        $file = Join-Path $catalogue 'intune/device-configuration.json'
        $entry = Get-Content $file -Raw | ConvertFrom-Json
        $entry.children[0].ids = $true
        $entry | ConvertTo-Json -Depth 10 | Set-Content $file
        $script:Responses['beta|deviceManagement/deviceConfigurations/fa4efa4e-0000-4000-8000-00000000d001/assignments'] = @(
            [pscustomobject]@{ id = 'b' }, [pscustomobject]@{ id = 'B' }, [pscustomobject]@{ id = 'a' })

        $null = Backup-MtTenant -Path (Join-Path $TestDrive 'store') -CataloguePath $catalogue -Service intune
        $windows = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000d001').Json | ConvertFrom-Json -AsHashtable
        $windows.assignments | Should -Be @('B', 'a', 'b')
    }

    It 'sends the redact list of the entry through the engine seam' {
        $catalogue = Join-Path $TestDrive 'catalogue-redact'
        Copy-Item -Path $script:CataloguePath -Destination $catalogue -Recurse
        $file = Join-Path $catalogue 'entra/named-location.json'
        $entry = Get-Content $file -Raw | ConvertFrom-Json
        $entry.redact = @('ipRanges')
        $entry | ConvertTo-Json -Depth 10 | Set-Content $file

        $null = Backup-MtTenant -Path (Join-Path $TestDrive 'store') -CataloguePath $catalogue -Type 'entra/named-location'
        Should -Invoke -ModuleName Maester Protect-MtBackupJson -Times 1 -Exactly -ParameterFilter { $PropertyName -contains 'ipRanges' }
    }

    It 'lists what it would read with -WhatIf, and reads and writes nothing' {
        # What if messages go to the host, not to a stream, so a transcript is the way to read them.
        $transcript = Join-Path $TestDrive 'whatif.txt'
        $null = Start-Transcript -Path $transcript -Force
        try {
            Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -WhatIf
        } finally {
            $null = Stop-Transcript
        }
        $output = Get-Content -LiteralPath $transcript -Raw
        $output | Should -Match 'GET beta/identity/conditionalAccess/policies'
        $output | Should -Match 'GET beta/deviceManagement/deviceConfigurations/\{id\}/assignments'
        $output | Should -Not -Match 'GET v1.0/groups'
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0
        Should -Invoke -ModuleName Maester Get-MtBackupStore -Times 0
        Should -Invoke -ModuleName Maester Test-MtConnection -Times 0
    }

    It 'lists the reads of the directory tier with -WhatIf -All, and what adds them' {
        $transcript = Join-Path $TestDrive 'whatif-directory.txt'
        $null = Start-Transcript -Path $transcript -Force
        try {
            Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -All -WhatIf
        } finally {
            $null = Stop-Transcript
        }
        $output = Get-Content -LiteralPath $transcript -Raw
        $output | Should -Match 'GET v1.0/groups \(large data set, paged\), then GET v1.0/groups/\{id\}/members for each object, then GET v1.0/groups/\{id\}/owners for each object \[added by -All\]'
        # The configuration is read by every run: -All adds only the large data sets.
        $output | Should -Match 'GET beta/identity/conditionalAccess/policies"'
        $output | Should -Match 'snapshot of 5 type'
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0
    }

    It 'shows what -Type and -CloudUsersAndGroupsOnly add with -WhatIf' {
        $transcript = Join-Path $TestDrive 'whatif-cloud.txt'
        $null = Start-Transcript -Path $transcript -Force
        try {
            Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type Groups -CloudUsersAndGroupsOnly -WhatIf
        } finally {
            $null = Stop-Transcript
        }
        $output = Get-Content -LiteralPath $transcript -Raw
        $output | Should -Match ([regex]::Escape('GET v1.0/groups?$filter=onPremisesSyncEnabled ne true (large data set, paged)'))
        $output | Should -Match ([regex]::Escape('[added by -Type Groups] [-CloudUsersAndGroupsOnly: Graph leaves out the objects synced from on-premises AD'))
        $output | Should -Not -Match 'conditionalAccess'
        $output | Should -Match 'snapshot of 1 type'
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequest -Times 0
    }

    It 'needs a Graph connection' {
        Mock -ModuleName Maester Test-MtConnection { $false }
        { Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath } | Should -Throw '*Connect-Maester*'
        Should -Invoke -ModuleName Maester Get-MtBackupStore -Times 0
    }

    It 'releases the lock when a write fails, and writes no manifest' {
        Mock -ModuleName Maester Write-MtBackupObject { throw 'disk full' }
        { Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath } | Should -Throw '*disk full*'
        $script:LockReleased | Should -BeTrue
        Should -Invoke -ModuleName Maester Write-MtBackupManifest -Times 0
    }

    It 'chooses the snapshot id inside the lock, and waits for the next second when the store has that id' {
        $script:Checked = [System.Collections.Generic.List[object]]::new()
        Mock -ModuleName Maester Test-MtBackupSnapshot {
            $script:Checked.Add([pscustomobject]@{ Id = $SnapshotId; LockTaken = $script:LockTaken })
            $script:Checked.Count -eq 1
        }
        Mock -ModuleName Maester Start-Sleep { }
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath

        $script:Checked.Count | Should -Be 2
        $script:Checked.LockTaken | Should -Not -Contain $false
        $summary.SnapshotId | Should -Be $script:Checked[1].Id
        $script:Manifest.snapshotId | Should -Be $summary.SnapshotId
        # ConvertFrom-Json reads startedAt as a date.
        ([datetime]$script:Manifest.startedAt).ToUniversalTime().ToString('yyyyMMddTHHmmssZ', [cultureinfo]::InvariantCulture) | Should -Be $summary.SnapshotId.Substring(0, 16)
        Should -Invoke -ModuleName Maester Start-Sleep -Times 1 -Exactly
    }

    It 'stops when the store keeps having the id' {
        Mock -ModuleName Maester Test-MtBackupSnapshot { $true }
        Mock -ModuleName Maester Start-Sleep { }
        { Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath } | Should -Throw '*no free snapshot id*'
        $script:LockReleased | Should -BeTrue
        Should -Invoke -ModuleName Maester Write-MtBackupManifest -Times 0
    }
}

Describe 'Backup-MtTenant: the Graph endpoint a delta link is checked against' {
    BeforeEach {
        Mock -ModuleName Maester Test-MtConnection { $true }
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Test-MtBackupSnapshot { $false }
        Mock -ModuleName Maester Enter-MtBackupStoreLock { $lock = [pscustomobject]@{}; $lock | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }; $lock }
        Mock -ModuleName Maester Write-MtBackupManifest { $script:Manifest = $ManifestJson | ConvertFrom-Json; '/store/snapshots/x.json' }
        Mock -ModuleName Maester Test-MtBackupCachedRead { $false }
        Mock -ModuleName Maester Get-MtBackupDeltaBase { [pscustomobject]@{ Base = $null; Reason = 'no snapshot read it' } }
        Mock -ModuleName Maester Read-MtBackupType {
            [pscustomobject]@{ Type = [string]$Entry.type; Status = 'complete'; Objects = @(); Gaps = @(); Refs = @()
                Delta = [ordered]@{ read = 'full'; link = 'https://graph.microsoft.us/v1.0/groups/delta?$deltatoken=t'; baseline = $null; changes = $null; from = $null } }
        }
        $script:DeltaCatalogue = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue-delta").Path
    }

    It 'checks the delta link against the endpoint Get-MgEnvironment gives for the connection' {
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000'; Environment = 'USGov' } }
        Mock -ModuleName Maester Get-MgEnvironment { [pscustomobject]@{ Name = $Name; GraphEndpoint = 'https://graph.microsoft.us' } }
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:DeltaCatalogue -Type Groups -Confirm:$false
        Should -Invoke -ModuleName Maester Get-MtBackupDeltaBase -Times 1 -Exactly -ParameterFilter { $GraphEndpoint -eq 'https://graph.microsoft.us' }
        Should -Invoke -ModuleName Maester Get-MgEnvironment -ParameterFilter { $Name -eq 'USGov' }
    }

    It 'reads the type in full, and assumes no cloud, when the endpoint cannot be resolved (<Name>)' -ForEach @(
        @{ Name = 'an environment Get-MgEnvironment does not know'; Environment = 'Unknown' }
        @{ Name = 'no environment on the connection'; Environment = '' }
    ) {
        $script:TestEnvironment = $Environment
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000'; Environment = $script:TestEnvironment } }
        Mock -ModuleName Maester Get-MgEnvironment { $null }
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:DeltaCatalogue -Type Groups -Confirm:$false
        Should -Invoke -ModuleName Maester Get-MtBackupDeltaBase -Times 0 -Exactly
        Should -Invoke -ModuleName Maester Read-MtBackupType -Times 1 -Exactly -ParameterFilter { $null -eq $DeltaBase }
        # A full read: the link Graph gave is kept for the next run, which checks it before use.
        ($script:Manifest.types | Where-Object type -EQ 'entra/group').delta.link | Should -Be 'https://graph.microsoft.us/v1.0/groups/delta?$deltatoken=t'
    }

    It 'keeps no delta link when the read fell back from an incremental attempt that filled the cache' {
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000'; Environment = 'Global' } }
        Mock -ModuleName Maester Read-MtBackupType {
            [pscustomobject]@{ Type = [string]$Entry.type; Status = 'complete'; Objects = @(); Gaps = @(); Refs = @(); KeepLink = $false
                Delta = [ordered]@{ read = 'full'; link = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=t'; baseline = $null; changes = $null; from = $null } }
        }
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:DeltaCatalogue -Type Groups -Confirm:$false
        $record = $script:Manifest.types | Where-Object type -EQ 'entra/group'
        $record.delta.read | Should -Be 'full'
        $record.delta.PSObject.Properties.Name | Should -Not -Contain 'link'
    }

    It 'keeps no delta link when the session cache could answer the read with older responses' {
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000'; Environment = 'Global' } }
        Mock -ModuleName Maester Test-MtBackupCachedRead { $true }
        $null = Backup-MtTenant -Path $TestDrive -CataloguePath $script:DeltaCatalogue -Type Groups -Confirm:$false
        Should -Invoke -ModuleName Maester Get-MtBackupDeltaBase -Times 0 -Exactly
        $record = $script:Manifest.types | Where-Object type -EQ 'entra/group'
        $record.delta.read | Should -Be 'full'
        $record.delta.PSObject.Properties.Name | Should -Not -Contain 'link'
    }
}
