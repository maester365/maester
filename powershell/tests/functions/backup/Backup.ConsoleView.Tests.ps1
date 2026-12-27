# The console view of Backup-MtTenant: the changes it counts against the last snapshot, the totals it asks Graph for,
# what it writes when the console is not a terminal, the backup.* run events and the summary object.
BeforeAll {
    # The console view of Backup-MtTenant as in CI: lines, never the live dashboard, even when the tests run in a terminal.
    $script:OutputModeBefore = $env:MAESTER_OUTPUT_MODE
    $env:MAESTER_OUTPUT_MODE = 'Stream'
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:CataloguePath = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue").Path
    $script:TenantId = 'fa4efa4e-0000-4000-8000-000000000000'

    # The console mode of CI or redirected output, without colour, so the lines can be compared as text.
    $script:StreamConsole = [pscustomobject]@{
        PSTypeName = 'Maester.ConsoleMode'; Mode = 'Stream'; CI = $null; Ansi = $false; ColorDepth = 'None'; Unicode = $false; Width = 120; Taskbar = $false; Hyperlink = $false
    }

    # A manifest with one type record, as ConvertFrom-Json gives it.
    function script:New-TestManifest {
        param([string] $Tenant = $script:TenantId, [object[]] $Types)
        [pscustomobject]@{ tenantId = $Tenant; types = $Types }
    }
    function script:New-TestRecord {
        param([string] $Type, [string] $Status = 'complete', [string] $Scope, [hashtable] $Objects = @{})
        $record = [ordered]@{ type = $Type; status = $Status; count = $Objects.Count; objects = @(foreach ($key in $Objects.Keys) { [pscustomobject]@{ key = $key; name = $key; sha256 = "sha-$key"; contentHash = $Objects[$key] } }) }
        if ($Scope) { $record.scope = $Scope }
        [pscustomobject]$record
    }
}

AfterAll {
    $env:MAESTER_OUTPUT_MODE = $script:OutputModeBefore
}

Describe 'Counting the changes against the last snapshot' {
    It 'counts added, changed, unchanged and removed objects' {
        & (Get-Module Maester) {
            $hashes = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
            $hashes['a'] = 'h-a'; $hashes['b'] = 'h-b'; $hashes['c'] = 'h-c'
            $counter = New-MtBackupChangeCounter -Previous ([pscustomobject]@{ SnapshotId = 'earlier'; Hashes = $hashes; Reason = $null })

            Add-MtBackupTypeChange -Counter $counter -Key 'a' -ContentHash 'h-a' | Should -Be 'unchanged'
            Add-MtBackupTypeChange -Counter $counter -Key 'b' -ContentHash 'h-b2' | Should -Be 'changed'
            Add-MtBackupTypeChange -Counter $counter -Key 'd' -ContentHash 'h-d' | Should -Be 'added'
            $null = Complete-MtBackupTypeChange -Counter $counter -Comparable

            $counter.Compared | Should -BeTrue
            $counter.Objects | Should -Be 3
            $counter.Added | Should -Be 1
            $counter.Changed | Should -Be 1
            $counter.Unchanged | Should -Be 1
            # c is in the earlier snapshot and not in this one.
            $counter.Removed | Should -Be 1
            $counter.SnapshotId | Should -Be 'earlier'
        }
    }

    It 'compares nothing on a first backup' {
        & (Get-Module Maester) {
            $counter = New-MtBackupChangeCounter -Previous ([pscustomobject]@{ SnapshotId = $null; Hashes = $null; Reason = 'first backup' })
            Add-MtBackupTypeChange -Counter $counter -Key 'a' -ContentHash 'h-a' | Should -BeNullOrEmpty
            $null = Complete-MtBackupTypeChange -Counter $counter -Comparable
            $counter.Compared | Should -BeFalse
            $counter.Reason | Should -Be 'first backup'
            $counter.Objects | Should -Be 1
            ($counter.Added + $counter.Changed + $counter.Unchanged + $counter.Removed) | Should -Be 0
        }
    }

    It 'reports nothing as removed when this run could not read the type' {
        & (Get-Module Maester) {
            $hashes = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
            $hashes['a'] = 'h-a'
            $counter = New-MtBackupChangeCounter -Previous ([pscustomobject]@{ SnapshotId = 'earlier'; Hashes = $hashes; Reason = $null })
            $null = Complete-MtBackupTypeChange -Counter $counter
            $counter.Compared | Should -BeFalse
            $counter.Removed | Should -Be 0
        }
    }

    Context 'Get-MtBackupPreviousType' {
        BeforeEach {
            $script:Manifests = @{}
            Mock -ModuleName Maester Read-MtBackupManifest { $script:Manifests[$SnapshotId] }
        }

        It 'uses the newest snapshot that read the type, and reads each manifest once' {
            $script:Manifests['s1'] = New-TestManifest -Types @(New-TestRecord -Type 'entra/user' -Objects @{ a = 'old' })
            $script:Manifests['s2'] = New-TestManifest -Types @(New-TestRecord -Type 'entra/user' -Status 'skipped'), @(New-TestRecord -Type 'entra/group' -Objects @{ g = 'h' })
            $cache = @{}
            $users = & (Get-Module Maester) { param($c) Get-MtBackupPreviousType -Store ([pscustomobject]@{}) -TenantId 'fa4efa4e-0000-4000-8000-000000000000' -Type 'entra/user' -SnapshotId 's1', 's2' -ManifestCache $c } $cache
            $groups = & (Get-Module Maester) { param($c) Get-MtBackupPreviousType -Store ([pscustomobject]@{}) -TenantId 'fa4efa4e-0000-4000-8000-000000000000' -Type 'entra/group' -SnapshotId 's1', 's2' -ManifestCache $c } $cache

            $users.SnapshotId | Should -Be 's1'
            $users.Hashes['a'] | Should -Be 'old'
            $users.Reason | Should -BeNullOrEmpty
            $groups.SnapshotId | Should -Be 's2'
            Should -Invoke -ModuleName Maester Read-MtBackupManifest -Times 2 -Exactly
        }

        It 'says first backup when no snapshot read the type' {
            $script:Manifests['s1'] = New-TestManifest -Types @(New-TestRecord -Type 'entra/group' -Objects @{ g = 'h' })
            $result = & (Get-Module Maester) { Get-MtBackupPreviousType -Store ([pscustomobject]@{}) -TenantId 'fa4efa4e-0000-4000-8000-000000000000' -Type 'entra/user' -SnapshotId 's1' }
            $result.Hashes | Should -BeNullOrEmpty
            $result.Reason | Should -Be 'first backup'
        }

        It 'does not compare a type read in another scope' {
            $script:Manifests['s1'] = New-TestManifest -Types @(New-TestRecord -Type 'entra/user' -Scope 'cloudOnly' -Objects @{ a = 'h' })
            $result = & (Get-Module Maester) { Get-MtBackupPreviousType -Store ([pscustomobject]@{}) -TenantId 'fa4efa4e-0000-4000-8000-000000000000' -Type 'entra/user' -Scope all -SnapshotId 's1' }
            $result.Hashes | Should -BeNullOrEmpty
            $result.Reason | Should -BeLike '*another scope (cloudOnly)*'
        }

        It 'does not compare a type the last snapshot could not read' {
            $script:Manifests['s1'] = New-TestManifest -Types @(New-TestRecord -Type 'entra/user' -Status 'forbidden')
            $result = & (Get-Module Maester) { Get-MtBackupPreviousType -Store ([pscustomobject]@{}) -TenantId 'fa4efa4e-0000-4000-8000-000000000000' -Type 'entra/user' -SnapshotId 's1' }
            $result.Hashes | Should -BeNullOrEmpty
            $result.Reason | Should -BeLike '*forbidden*'
        }
    }
}

Describe 'Get-MtBackupTypeCount' {
    BeforeEach {
        $script:CountCalls = [System.Collections.Generic.List[object]]::new()
        $script:CountResponse = '1234'
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            $script:CountCalls.Add([pscustomobject]@{ Uri = $RelativeUri[0]; Filter = $Filter; ConsistencyLevel = $ConsistencyLevel; OutputType = $OutputType; DisableCache = [bool]$DisableCache })
            if ($script:CountResponse -is [System.Management.Automation.ErrorRecord]) { throw $script:CountResponse }
            $script:CountResponse
        }
        $script:Users = [pscustomobject]@{ type = 'entra/user'; tier = 'directory'; source = [pscustomobject]@{ kind = 'graph'; path = '/users'; cloudOnly = [pscustomobject]@{ property = 'onPremisesSyncEnabled' } } }
        $script:Groups = [pscustomobject]@{ type = 'entra/group'; tier = 'directory'; source = [pscustomobject]@{ kind = 'graph'; path = '/groups'; cloudOnly = [pscustomobject]@{ filter = 'onPremisesSyncEnabled ne true'; property = 'onPremisesSyncEnabled' } } }
    }

    It 'asks Graph for the count of a directory collection, with ConsistencyLevel eventual and through the cache' {
        $count = & (Get-Module Maester) { param($e) Get-MtBackupTypeCount -Entry $e } $script:Users
        $count | Should -Be 1234
        $count | Should -BeOfType [int]
        $script:CountCalls.Count | Should -Be 1
        $script:CountCalls[0].Uri | Should -Be 'users/$count'
        $script:CountCalls[0].ConsistencyLevel | Should -Be 'eventual'
        $script:CountCalls[0].DisableCache | Should -BeFalse
        $script:CountCalls[0].Filter | Should -BeNullOrEmpty
    }

    It 'counts only the cloud objects with -CloudOnly' {
        $null = & (Get-Module Maester) { param($e) Get-MtBackupTypeCount -Entry $e -CloudOnly } $script:Users
        $null = & (Get-Module Maester) { param($e) Get-MtBackupTypeCount -Entry $e -CloudOnly } $script:Groups
        $script:CountCalls[0].Filter | Should -Be 'onPremisesSyncEnabled ne true'
        $script:CountCalls[1].Uri | Should -Be 'groups/$count'
        $script:CountCalls[1].Filter | Should -Be 'onPremisesSyncEnabled ne true'
    }

    It 'sends no request for a type Graph cannot count cheaply' {
        $config = [pscustomobject]@{ type = 'entra/conditional-access-policy'; tier = 'config'; source = [pscustomobject]@{ kind = 'graph'; path = '/identity/conditionalAccess/policies' } }
        $grants = [pscustomobject]@{ type = 'entra/oauth2-permission-grant'; tier = 'directory'; source = [pscustomobject]@{ kind = 'graph'; path = '/oauth2PermissionGrants' } }
        & (Get-Module Maester) { param($e) Get-MtBackupTypeCount -Entry $e } $config | Should -BeNullOrEmpty
        & (Get-Module Maester) { param($e) Get-MtBackupTypeCount -Entry $e } $grants | Should -BeNullOrEmpty
        $script:CountCalls.Count | Should -Be 0
    }

    It 'returns no total when the request fails or Graph sends no number' {
        $script:CountResponse = [System.Management.Automation.ErrorRecord]::new([System.Exception]::new('Forbidden'), 'x', 'PermissionDenied', $null)
        & (Get-Module Maester) { param($e) Get-MtBackupTypeCount -Entry $e } $script:Users | Should -BeNullOrEmpty
        $script:CountResponse = '{"error":"x"}'
        & (Get-Module Maester) { param($e) Get-MtBackupTypeCount -Entry $e } $script:Users | Should -BeNullOrEmpty
    }
}

Describe 'The console view' {
    AfterEach {
        & (Get-Module Maester) { $script:__MtBackupView = $null; $__MtSession.RunEvents = $null }
    }

    It 'shows the changes of an incremental read as changes, not as the tenant''s objects' {
        & (Get-Module Maester) {
            $entry = [pscustomobject]@{ type = 'entra/user'; service = 'entra'; displayName = 'User'; tier = 'directory' }
            $null = Start-MtBackupView -TenantId 't' -Path '/store' -Selection 'Users' -Type @($entry) -View None -Console ([pscustomobject]@{ Mode = 'Stream'; Unicode = $false })
            Start-MtBackupViewType -Entry $entry -Index 1 -Read incremental
            $script:__MtBackupView.Current.TotalKind | Should -Be 'changes'
            Update-MtBackupView -Phase changes
            # The pages of the delta query do not set a total from @odata.count: the total is the changes.
            Update-MtBackupView -Read 999 -ReadTotal 50000
            $script:__MtBackupView.Current.Total | Should -BeNullOrEmpty
            Update-MtBackupView -Total 7 -TotalKind changes
            $script:__MtBackupView.Current.Total | Should -Be 7
            $script:__MtBackupView.Current.Read | Should -Be 999
        }
    }

    It 'keeps the changes of an incremental read apart from the objects it writes, and forgets them when it falls back to a full read' {
        & (Get-Module Maester) {
            $entry = [pscustomobject]@{ type = 'entra/user'; service = 'entra'; displayName = 'User'; tier = 'directory' }
            $null = Start-MtBackupView -TenantId 't' -Path '/store' -Selection 'Users' -Type @($entry) -View None -Console ([pscustomobject]@{ Mode = 'Stream'; Unicode = $false })
            Start-MtBackupViewType -Entry $entry -Index 1 -Read incremental -From 'snap1'
            # One deletion and nothing to write: the write total is 0, the changes stay 1.
            Update-MtBackupView -Total 1 -TotalKind changes -Changes 1
            Update-MtBackupView -Phase write -Total 0 -TotalKind changes
            $script:__MtBackupView.Current.Changes | Should -Be 1
            $script:__MtBackupView.Current.Total | Should -Be 0

            Start-MtBackupViewType -Entry $entry -Index 1 -Read incremental -From 'snap1'
            Update-MtBackupView -Total 3 -TotalKind changes -Changes 3
            Update-MtBackupView -FullRead
            $current = $script:__MtBackupView.Current
            $current.ReadKind | Should -Be 'full'
            $current.From | Should -BeNullOrEmpty
            $current.Total | Should -BeNullOrEmpty
            $current.Changes | Should -BeNullOrEmpty
            $current.TotalKind | Should -Be 'objects'
        }
    }

    It 'takes the total of a full read from @odata.count when it had none, and counts each object written' {
        & (Get-Module Maester) {
            $entry = [pscustomobject]@{ type = 'entra/user'; service = 'entra'; displayName = 'User'; tier = 'directory' }
            $null = Start-MtBackupView -TenantId 't' -Path '/store' -Selection 'Users' -Type @($entry) -View None -Console ([pscustomobject]@{ Mode = 'Stream'; Unicode = $false })
            Start-MtBackupViewType -Entry $entry -Index 1 -Read full
            Update-MtBackupView -Phase list
            Update-MtBackupView -Read 999 -ReadTotal 2500
            $script:__MtBackupView.Current.Total | Should -Be 2500
            Update-MtBackupView -Phase write -Total 2400 -TotalKind objects
            Update-MtBackupView -Name 'Adele Vance'
            Update-MtBackupView -Name 'Megan Bowen'
            $script:__MtBackupView.Current.Done | Should -Be 2
            $script:__MtBackupView.Current.Name | Should -Be 'Megan Bowen'
            $script:__MtBackupView.Current.Total | Should -Be 2400
        }
    }

    It 'does nothing when there is no view' {
        & (Get-Module Maester) {
            $script:__MtBackupView = $null
            { Update-MtBackupView -Name 'x'; Complete-MtBackupViewType -Status complete; Stop-MtBackupView } | Should -Not -Throw
        }
    }

    It 'writes plain lines, only for the types worth one, and nothing to the success stream' {
        $result = & (Get-Module Maester) {
            param($console)
            $config = [pscustomobject]@{ type = 'entra/named-location'; service = 'entra'; displayName = 'Named location'; tier = 'config' }
            $users = [pscustomobject]@{ type = 'entra/user'; service = 'entra'; displayName = 'User'; tier = 'directory' }
            $failing = [pscustomobject]@{ type = 'intune/device-configuration'; service = 'intune'; displayName = 'Device configuration'; tier = 'config' }
            $output = & {
                $null = Start-MtBackupView -TenantId 'fa4efa4e-0000-4000-8000-000000000000' -Path '/store' -Selection 'Config, Users' -Type @($config, $users, $failing) -Console $console
                Start-MtBackupViewType -Entry $config -Index 1
                Update-MtBackupView -Phase write -Total 1
                Update-MtBackupView -Name 'Offices'
                Complete-MtBackupViewType -Status complete -Objects 1 -NewFiles 0
                Start-MtBackupViewType -Entry $users -Index 2
                Complete-MtBackupViewType -Status complete -Objects 61 -NewFiles 61
                Start-MtBackupViewType -Entry $failing -Index 3
                Complete-MtBackupViewType -Status forbidden -Objects 0 -Gaps @([pscustomobject]@{ type = 'intune/device-configuration'; key = $null; reason = 'forbidden'; detail = 'Missing DeviceManagementConfiguration.Read.All' })
                Stop-MtBackupView
            } 6>&1
            [pscustomobject]@{
                Success = @($output | Where-Object { $_ -isnot [System.Management.Automation.InformationRecord] })
                Lines   = @($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object { [string]$_ })
            }
        } $script:StreamConsole

        $result.Success | Should -BeNullOrEmpty
        $text = $result.Lines -join "`n"
        $text | Should -Not -Match ([regex]::Escape([string][char]27))
        $text | Should -BeLike '*Maester Backup*'
        $text | Should -BeLike '*Store      /store*'
        $text | Should -BeLike '*Selection  Config, Users (3 types)*'
        # A small config type with nothing to say gets no line; a large data set and a gap do.
        $text | Should -Not -BeLike '*Named location*'
        $text | Should -BeLike '*Entra ID - User: reading in full*'
        $text | Should -BeLike '*+ Entra ID - User  61 objects*'
        $text | Should -BeLike '*x Intune - Device configuration  0 objects  forbidden: Missing DeviceManagementConfiguration.Read.All*'
    }

    It 'sends the backup.* run events' {
        $events = & (Get-Module Maester) {
            $list = [System.Collections.Generic.List[object]]::new()
            $__MtSession.RunEvents = @{ Script = { param($e) $list.Add($e) }.GetNewClosure(); Sequence = 0; Sending = $false; Failure = $null; Error = $null; TestId = $null; Messages = @() }
            $entry = [pscustomobject]@{ type = 'entra/user'; service = 'entra'; displayName = 'User'; tier = 'directory' }
            $null = Start-MtBackupView -TenantId 't' -Path '/store' -Selection 'Users' -Type @($entry) -SnapshotId 'snap' -View None
            $hashes = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
            $hashes['a'] = 'h'
            $counter = New-MtBackupChangeCounter -Previous ([pscustomobject]@{ SnapshotId = 'earlier'; Hashes = $hashes })
            Start-MtBackupViewType -Entry $entry -Index 1 -Counter $counter
            Update-MtBackupView -Phase write -Total 1
            $null = Add-MtBackupTypeChange -Counter $counter -Key 'b' -ContentHash 'h2'
            Update-MtBackupView -Name 'b'
            $null = Complete-MtBackupTypeChange -Counter $counter -Comparable
            Complete-MtBackupViewType -Status complete -Objects 1 -NewFiles 1
            Stop-MtBackupView -Snapshot ([pscustomobject]@{ SnapshotId = 'snap'; Status = 'complete'; Types = 1; Objects = 1; NewFiles = 1; ComparedTypes = 1; Added = 1; Changed = 0; Removed = 1; Unchanged = 0; Gaps = @() })
            $list
        }
        $types = @($events.type)
        $types[0] | Should -Be 'backup.started'
        $types | Should -Contain 'backup.type.started'
        $types | Should -Contain 'backup.type.progress'
        $types[-2] | Should -Be 'backup.type.finished'
        $types[-1] | Should -Be 'backup.finished'
        $started = $events | Where-Object type -EQ 'backup.started'
        $started.snapshotId | Should -Be 'snap'
        $started.types | Should -Be 1
        $finished = $events | Where-Object type -EQ 'backup.type.finished'
        $finished.backupType | Should -Be 'entra/user'
        $finished.compared | Should -BeTrue
        $finished.added | Should -Be 1
        $finished.removed | Should -Be 1
        $done = $events | Where-Object type -EQ 'backup.finished'
        $done.completed | Should -BeTrue
        $done.added | Should -Be 1
        $done.removed | Should -Be 1
    }
}

Describe 'Get-MtBackupServiceName' {
    It 'names a service as the taxonomy does, in its own casing, and spells out one it does not know' {
        InModuleScope Maester {
            Get-MtBackupServiceName -Service 'entra' | Should -BeExactly 'Entra ID'
            Get-MtBackupServiceName -Service 'sharepoint' | Should -BeExactly 'SharePoint'
            Get-MtBackupServiceName -Service 'global-secure-access' | Should -BeExactly 'Global Secure Access'
            Get-MtBackupServiceName -Service 'made-up-service' | Should -BeExactly 'Made Up Service'
            Get-MtBackupServiceName -Service '' | Should -BeExactly 'Other'
        }
    }
}

Describe 'Write-MtBackupSummary' {
    It 'writes the services, the totals, the gaps with their types and how to see the changes' {
        $snapshot = [pscustomobject]@{
            SnapshotId = '20261226T014500Z_fa4efa4e-0000-4000-8000-000000000000'; Path = '/store'; ManifestPath = '/store/snapshots/x.json'; Status = 'partial'
            Types = 3; Objects = 70; NewFiles = 4; ComparedTypes = 2; Added = 2; Changed = 1; Removed = 1; Unchanged = 66; Incremental = @('entra/user')
            Duration = [timespan]::FromSeconds(75)
            Gaps = @([pscustomobject]@{ type = 'intune/device-configuration'; key = $null; reason = 'forbidden'; detail = 'x' })
            TypeResults = @(
                [pscustomobject]@{ Type = 'entra/user'; Service = 'Entra ID'; Status = 'complete'; Read = 'incremental'; Changes = 3; Objects = 61; NewFiles = 3; Compared = $true; Added = 2; Changed = 1; Removed = 1; Unchanged = 58; Gaps = 0 }
                [pscustomobject]@{ Type = 'entra/named-location'; Service = 'Entra ID'; Status = 'complete'; Read = 'full'; Changes = $null; Objects = 9; NewFiles = 1; Compared = $true; Added = 0; Changed = 0; Removed = 0; Unchanged = 8; Gaps = 0 }
                [pscustomobject]@{ Type = 'intune/device-configuration'; Service = 'Intune'; Status = 'forbidden'; Read = 'full'; Changes = $null; Objects = 0; NewFiles = 0; Compared = $false; Added = 0; Changed = 0; Removed = 0; Unchanged = 0; Gaps = 1 }
            )
        }
        $lines = @(& (Get-Module Maester) { param($s, $c) Write-MtBackupSummary -Snapshot $s -Console $c } $snapshot $script:StreamConsole 6>&1 | ForEach-Object { [string]$_ })
        $text = $lines -join "`n"
        $text | Should -Match 'Entra ID\s+2\s+70\s+4\s+2\s+1\s+1\s+0'
        $text | Should -Match 'Intune\s+1\s+0\s+0\s+0\s+0\s+0\s+1'
        $text | Should -BeLike '*3 types  70 objects (4 new files, 66 already in the store)  +2 added  ~1 changed  -1 removed  66 unchanged  (1:15)*'
        $text | Should -BeLike '*1 type was not compared*'
        $text | Should -BeLike '*Incremental entra/user (3 changes)*'
        $text | Should -BeLike '*Gaps        1 forbidden: intune/device-configuration*'
        $text | Should -BeLike '*Snapshot    20261226T014500Z_fa4efa4e-0000-4000-8000-000000000000*'
        $text | Should -BeLike "*Compare-MtBackup -Path '/store' shows each change*"
    }

    It 'says a first backup has nothing to compare, and leaves out the table with -Compact' {
        $snapshot = [pscustomobject]@{
            SnapshotId = 's'; Path = '/store'; ManifestPath = $null; Status = 'complete'; Types = 1; Objects = 2; NewFiles = 2; ComparedTypes = 0
            Added = 0; Changed = 0; Removed = 0; Unchanged = 0; Incremental = @(); Gaps = @()
            TypeResults = @([pscustomobject]@{ Type = 'entra/named-location'; Service = 'Entra ID'; Status = 'complete'; Objects = 2; NewFiles = 2; Compared = $false; Added = 0; Changed = 0; Removed = 0; Unchanged = 0; Gaps = 0 })
        }
        $text = @(& (Get-Module Maester) { param($s, $c) Write-MtBackupSummary -Snapshot $s -Console $c -Compact } $snapshot $script:StreamConsole 6>&1 | ForEach-Object { [string]$_ }) -join "`n"
        $text | Should -BeLike '*No type had an earlier snapshot to compare with*'
        $text | Should -Not -BeLike '*Service*Types*Objects*'
        $text | Should -Not -BeLike '*added*'
        $text | Should -BeLike "*Get-MtBackupObject -Path '/store' lists what was stored*"
    }
}

Describe 'Backup-MtTenant with the console view' {
    BeforeEach {
        $script:Earlier = '20261225T010000Z_fa4efa4e-0000-4000-8000-000000000000'
        Mock -ModuleName Maester Test-MtConnection { $true }
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000' } }
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Test-MtBackupSnapshot { $false }
        Mock -ModuleName Maester Get-MtBackupSnapshot { $script:Earlier }
        # The earlier snapshot: two named locations, one of which is gone now and one changed; and a third object
        # that is still there.
        Mock -ModuleName Maester Read-MtBackupManifest {
            [pscustomobject]@{
                tenantId = 'fa4efa4e-0000-4000-8000-000000000000'
                types    = @(
                    [pscustomobject]@{ type = 'entra/named-location'; status = 'complete'; count = 2; objects = @(
                            [pscustomobject]@{ key = 'fa4efa4e-0000-4000-8000-00000000b001'; name = 'Offices'; sha256 = 'sha-old'; contentHash = 'old' }
                            [pscustomobject]@{ key = 'fa4efa4e-0000-4000-8000-00000000b009'; name = 'Gone'; sha256 = 'sha-gone'; contentHash = 'gone' }
                        )
                    }
                    [pscustomobject]@{ type = 'entra/conditional-access-policy'; status = 'complete'; count = 1; objects = @(
                            [pscustomobject]@{ key = 'fa4efa4e-0000-4000-8000-00000000ca01'; name = 'First'; sha256 = 'sha'; contentHash = 'hash-fa4efa4e-0000-4000-8000-00000000ca01' }
                        )
                    }
                )
            }
        }
        Mock -ModuleName Maester Enter-MtBackupStoreLock { $lock = [pscustomobject]@{}; $lock | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }; $lock }
        Mock -ModuleName Maester Write-MtBackupObject { [pscustomobject]@{ Key = $Key; Name = $Name; Sha256 = "sha-$Key"; ContentHash = "hash-$Key"; Written = $Key -like '*b001' } }
        Mock -ModuleName Maester Write-MtBackupManifest { '/store/snapshots/x.json' }
        Mock -ModuleName Maester Protect-MtBackupJson { $Json }
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            switch ("$ApiVersion|$($RelativeUri[0])") {
                'v1.0|identity/conditionalAccess/namedLocations' { '{"id":"fa4efa4e-0000-4000-8000-00000000b001","displayName":"Offices"}' }
                'beta|identity/conditionalAccess/policies' { '{"id":"fa4efa4e-0000-4000-8000-00000000ca01","displayName":"First"}'; '{"id":"fa4efa4e-0000-4000-8000-00000000ca02","displayName":"Second"}' }
                default { throw "No mock response for $ApiVersion|$($RelativeUri[0])" }
            }
        }
    }

    It 'returns one summary object with the changes since the last snapshot, and writes the view to the host only' {
        $output = @(Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type 'entra/named-location', 'entra/conditional-access-policy' 6>$null)
        $output.Count | Should -Be 1
        $summary = $output[0]
        $summary.PSObject.TypeNames | Should -Contain 'Maester.BackupSnapshotSummary'
        $summary.Types | Should -Be 2
        $summary.Objects | Should -Be 3
        $summary.NewFiles | Should -Be 1
        $summary.ComparedTypes | Should -Be 2
        # Named locations: Offices changed, Gone removed. Policies: First unchanged, Second added.
        $summary.Added | Should -Be 1
        $summary.Changed | Should -Be 1
        $summary.Removed | Should -Be 1
        $summary.Unchanged | Should -Be 1
        $summary.Duration | Should -BeOfType [timespan]
        $locations = $summary.TypeResults | Where-Object Type -EQ 'entra/named-location'
        $locations.Service | Should -Be 'Entra ID'
        $locations.Compared | Should -BeTrue
        $locations.ComparedWith | Should -Be $script:Earlier
        $locations.Changed | Should -Be 1
        $locations.Removed | Should -Be 1
        $locations.Read | Should -Be 'full'
        # The properties the summary had before stay.
        foreach ($name in 'SnapshotId', 'TenantId', 'Path', 'ManifestPath', 'Status', 'Selection', 'CloudUsersAndGroupsOnly', 'Incremental', 'Gaps') {
            $summary.PSObject.Properties.Name | Should -Contain $name
        }
    }

    It 'compares nothing on the first backup of the tenant' {
        Mock -ModuleName Maester Get-MtBackupSnapshot { @() }
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type 'entra/named-location' 6>$null
        $summary.ComparedTypes | Should -Be 0
        $summary.Added | Should -Be 0
        $summary.TypeResults[0].Compared | Should -BeFalse
        Should -Invoke -ModuleName Maester Read-MtBackupManifest -Times 0 -Exactly
    }

    It 'writes no view with -ConsoleView None' {
        $lines = @(Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type 'entra/named-location' -ConsoleView None 6>&1 | Where-Object { $_ -is [System.Management.Automation.InformationRecord] })
        $lines | Should -BeNullOrEmpty
    }
}
