BeforeAll {
    # Load only the engine DLL, as the other engine tests do, so these run without Maester's dependencies.
    Import-Module "$PSScriptRoot/../../../lib/Maester.Engine.dll" -Force
    # Times show in the computer's time zone; pin UTC so the expected text is the same everywhere.
    [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::TimeZone = [System.TimeZoneInfo]::Utc

    $script:tenant = 'fa4efa4e-0000-4000-8000-000000000000'
    $script:root = Join-Path $TestDrive 'store'
    $store = [Maester.Engine.Backup.MtBackupStore]::Open((New-Item -ItemType Directory -Force -Path $script:root).FullName)
    $ca = 'entra/conditional-access-policy'
    $nl = 'entra/named-location'
    $script:ids = @()

    # Three daily backups: the MFA policy goes from report-only to on in the second, its modifiedDateTime (volatile)
    # changes every day, a named location is removed in the third, and role assignments are always forbidden.
    foreach ($day in 1..3) {
        $id = "202612{0:d2}T010000Z_$($script:tenant)" -f (19 + $day)
        $script:ids += $id
        $state = if ($day -eq 1) { 'enabledForReportingButNotEnforced' } else { 'enabled' }
        $policy = [ordered]@{ displayName = 'Require MFA'; id = 'fa4efa4e-0000-4000-8000-00000000c001'; modifiedDateTime = "2026-12-$(19 + $day)T00:00:00Z"; state = $state; conditions = [ordered]@{ users = [ordered]@{ includeUsers = @('All') } } } | ConvertTo-Json -Depth 5 -Compress
        $refs = @($store.WriteObject($ca, 'v1.0', '/identity/conditionalAccess/policies', 'fa4efa4e-0000-4000-8000-00000000c001', 'Require MFA', $policy, [string[]]@('modifiedDateTime')))
        $locations = @()
        $locations += $store.WriteObject($nl, 'v1.0', '/identity/conditionalAccess/namedLocations', 'fa4efa4e-0000-4000-8000-00000000b001', 'Head office', '{"displayName":"Head office","id":"fa4efa4e-0000-4000-8000-00000000b001"}', [string[]]@())
        if ($day -lt 3) {
            $locations += $store.WriteObject($nl, 'v1.0', '/identity/conditionalAccess/namedLocations', 'fa4efa4e-0000-4000-8000-00000000b002', 'Branch', '{"displayName":"Branch","id":"fa4efa4e-0000-4000-8000-00000000b002"}', [string[]]@())
        }
        $toEntry = { param($r) [ordered]@{ key = $r.Key; name = $r.Name; sha256 = $r.Sha256; contentHash = $r.ContentHash } }
        $manifest = [ordered]@{
            formatVersion = '1.0.0'; snapshotId = $id; tenantId = $script:tenant
            startedAt = "2026-12-$(19 + $day)T01:00:00Z"; completedAt = "2026-12-$(19 + $day)T01:01:00Z"; maesterVersion = '3.1.0'; status = 'partial'
            types = @(
                [ordered]@{ type = $ca; status = 'complete'; count = 1; objects = @($refs | ForEach-Object { & $toEntry $_ }) }
                [ordered]@{ type = 'entra/role-assignment'; status = 'forbidden'; count = 0; objects = @() }
                [ordered]@{ type = 'entra/agreement'; status = 'complete'; count = 0; objects = @() }
                [ordered]@{ type = $nl; status = 'complete'; count = $locations.Count; objects = @($locations | ForEach-Object { & $toEntry $_ }) }
                [ordered]@{ type = 'teams/meeting-policy'; status = 'skipped'; count = 0; objects = @() }
            )
            gaps = @([ordered]@{ type = 'entra/role-assignment'; key = $null; reason = 'forbidden'; detail = 'Forbidden' })
        }
        $null = $store.WriteManifest(($manifest | ConvertTo-Json -Depth 10))
    }
    $script:store = $store
    $script:model = [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::new($store, $script:tenant)

    function Send-Key([object] $Browser, [System.ConsoleKey] $Key, [char] $Char = [char]0) {
        $null = $Browser.Handle([Maester.Engine.Backup.Browser.MtInput]::FromKey($Key, $Char, 0))
    }
    function Get-Frame([object] $Browser, [int] $Width = 120, [int] $Height = 24) {
        $frame = [Maester.Engine.Backup.Browser.MtScreenBuffer]::new($Width, $Height)
        $Browser.Render($frame)
        $frame.ToString()
    }
}

Describe 'MtBackupBrowserModel' {
    It 'lists the backups newest first' {
        $script:model.Snapshots.SnapshotId | Should -Be @($script:ids[2], $script:ids[1], $script:ids[0])
    }

    It 'lists the types with objects and the gaps, and every type on request' {
        $types = $script:model.GetTypes($script:ids[0], $false)
        $types.Type | Should -Be @('entra/conditional-access-policy', 'entra/named-location', 'entra/role-assignment')
        ($types | Where-Object Type -eq 'entra/role-assignment').IsGap | Should -BeTrue
        ($types | Where-Object Type -eq 'entra/named-location').Count | Should -Be 2
        $script:model.GetTypes($script:ids[0], $true).Count | Should -Be 5
    }

    It 'pretty-prints an object and marks its volatile lines' {
        $object = $script:model.GetObjects($script:ids[0], 'entra/conditional-access-policy')[0]
        $lines = $script:model.GetJsonLines($object.Sha256)
        $lines[0].Text | Should -Be '{'
        ($lines | Where-Object Volatile).Text | Should -Be @('  "modifiedDateTime": "2026-12-20T00:00:00Z",')
        ($lines | Where-Object Path -eq 'state').Text | Should -Be '  "state": "enabledForReportingButNotEnforced"'
    }

    It 'diffs two versions with the removed line before the added one, and hides volatile lines' {
        $a = $script:model.GetObjects($script:ids[0], 'entra/conditional-access-policy')[0].Sha256
        $b = $script:model.GetObjects($script:ids[1], 'entra/conditional-access-policy')[0].Sha256
        $changed = @($script:model.Diff($a, $b, $false) | Where-Object { $_.Kind -ne 'Same' })
        $changed.Kind | Should -Be @('Removed', 'Added')
        $changed.Text | Should -Be @('  "state": "enabledForReportingButNotEnforced"', '  "state": "enabled"')
        @($script:model.Diff($a, $b, $true) | Where-Object { $_.Kind -ne 'Same' }).Count | Should -Be 4
    }

    It 'gives an object''s versions as runs of backups with the same content hash' {
        $versions = $script:model.GetHistory('entra/conditional-access-policy', 'fa4efa4e-0000-4000-8000-00000000c001')
        $versions.Count | Should -Be 2
        $versions[0].FirstSnapshotId | Should -Be $script:ids[0]
        $versions[0].BackupCount | Should -Be 1
        $versions[1].FirstSnapshotId | Should -Be $script:ids[1]
        $versions[1].LastSnapshotId | Should -Be $script:ids[2]
        $versions[1].BackupCount | Should -Be 2
    }

    It 'ends a version when the object is missing from a backup' {
        $versions = $script:model.GetHistory('entra/named-location', 'fa4efa4e-0000-4000-8000-00000000b002')
        $versions.Count | Should -Be 1
        $versions[0].LastSnapshotId | Should -Be $script:ids[1]
        $versions[0].RemovedInSnapshotId | Should -Be $script:ids[2]
    }

    It 'blames each line on the backup where it last changed, skipping volatile properties' {
        $blame = $script:model.GetBlame('entra/conditional-access-policy', 'fa4efa4e-0000-4000-8000-00000000c001')
        $state = $blame | Where-Object Text -eq '  "state": "enabled"'
        $state.SnapshotId | Should -Be $script:ids[1]
        $state.Version | Should -Be 2
        ($blame | Where-Object Text -like '*"displayName"*').SnapshotId | Should -Be $script:ids[0]
        @($blame | Where-Object Text -like '*modifiedDateTime*').Count | Should -Be 0
    }
}

Describe 'MtBackupBrowser' {
    It 'opens on the newest backup with the first type that has objects' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        $browser.CurrentSnapshot.SnapshotId | Should -Be $script:ids[2]
        $browser.SelectedType.Type | Should -Be 'entra/conditional-access-policy'
        $frame = Get-Frame -Browser $browser -Height 36
        $frame | Should -Match 'Require MFA'
        $frame | Should -Match '"state": "enabled"'
        $frame | Should -Not -Match '"modifiedDateTime"'
        $frame | Should -Match 'forbidden'
    }

    It 'shows volatile properties on v' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        Send-Key -Browser $browser -Key 'V' -Char 'v'
        Get-Frame -Browser $browser | Should -Match 'modifiedDateTime'
    }

    It 'shows where an object was read from, and a details panel that i turns on' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        $frame = Get-Frame -Browser $browser -Width 180 -Height 30
        $frame | Should -Not -Match '◆ Details'
        # With the panel off, the address shows above the JSON.
        $frame | Should -Match '│ GET https://graph\.microsoft\.com/v1\.0/identity/conditionalAccess/policies'
        Send-Key -Browser $browser -Key 'I' -Char 'i'
        $frame = Get-Frame -Browser $browser -Width 180 -Height 30
        $frame | Should -Match '◆ Details'
        $frame | Should -Match 'API version\s+v1\.0'
        $frame | Should -Match 'Volatile\s+modifiedDateTime'
        $frame | Should -Match 'History\s+2 versions'
        Send-Key -Browser $browser -Key 'U' -Char 'u'
        $browser.PendingCopy | Should -Be 'https://graph.microsoft.com/v1.0/identity/conditionalAccess/policies'
    }

    It 'shows why a type was not read' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        Send-Key -Browser $browser -Key 'A' -Char 'a'
        $type = $script:model.GetTypes($script:ids[2], $true) | Where-Object Type -EQ 'entra/role-assignment'
        $type.GapDetail | Should -Be 'Forbidden'
    }

    It 'shows the tenant''s name and default domain before its ID' {
        $root = (New-Item -ItemType Directory -Force -Path (Join-Path $TestDrive 'named')).FullName
        $named = [Maester.Engine.Backup.MtBackupStore]::Open($root)
        $org = '{"displayName":"Fabrikam Test","id":"fa4efa4e-0000-4000-8000-000000000000","verifiedDomains":[{"isDefault":false,"name":"fa4efa4e.onmicrosoft.com"},{"isDefault":true,"name":"fabrikam.example"}]}'
        $ref = $named.WriteObject('entra/organization', 'beta', '/organization', 'fa4efa4e-0000-4000-8000-000000000000', 'Fabrikam Test', $org, [string[]]@())
        $id = "20261220T010000Z_$($script:tenant)"
        $manifest = [ordered]@{
            formatVersion = '1.0.0'; snapshotId = $id; tenantId = $script:tenant
            startedAt = '2026-12-20T01:00:00Z'; completedAt = '2026-12-20T01:01:00Z'; maesterVersion = '3.1.0'; status = 'complete'
            types = @([ordered]@{ type = 'entra/organization'; status = 'complete'; count = 1; objects = @([ordered]@{ key = $ref.Key; name = $ref.Name; sha256 = $ref.Sha256; contentHash = $ref.ContentHash }) })
            gaps = @()
        }
        $null = $named.WriteManifest(($manifest | ConvertTo-Json -Depth 10))
        $namedModel = [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::new($named, $script:tenant)
        $namedModel.TenantName | Should -Be 'Fabrikam Test'
        $namedModel.TenantDomain | Should -Be 'fabrikam.example'
        $frame = Get-Frame -Browser ([Maester.Engine.Backup.Browser.MtBackupBrowser]::new($namedModel))
        $frame | Should -Match 'Fabrikam Test  fabrikam\.example\s*\n'
        $frame | Should -Match "$($script:tenant)\s*\n"
        $script:model.TenantName | Should -BeNullOrEmpty
    }

    It 'lists the products, then their types, with the objects of the selected type in their own pane' {
        $names = [System.Collections.Generic.Dictionary[string, string]]::new()
        $names['entra'] = 'Entra ID'
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model, $names)
        $frame = Get-Frame -Browser $browser
        $frame | Should -Match '▾ Entra ID'
        $frame | Should -Match '█▀▄ ▄▀█ █▀▀ █▄▀'
        $frame | Should -Match '◆ Objects  1'
        $browser.TreeLabels | Should -Not -Contain '    Require MFA'
        # Left from a type goes to its product, and closes it.
        Send-Key -Browser $browser -Key 'LeftArrow'
        Send-Key -Browser $browser -Key 'LeftArrow'
        $browser.SelectedType | Should -BeNullOrEmpty
        Get-Frame -Browser $browser | Should -Match '▸ Entra ID'
        Send-Key -Browser $browser -Key 'E' -Char 'e'
        Get-Frame -Browser $browser | Should -Match '· named-location'
    }

    It 'moves from the types to the objects to the JSON with the arrows' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        Send-Key -Browser $browser -Key 'RightArrow'
        Send-Key -Browser $browser -Key 'RightArrow'
        Send-Key -Browser $browser -Key 'DownArrow'
        Get-Frame -Browser $browser | Should -Match '"conditions": \{'
        Send-Key -Browser $browser -Key 'LeftArrow'
        Send-Key -Browser $browser -Key 'LeftArrow'
        Send-Key -Browser $browser -Key 'DownArrow'
        $browser.SelectedType.Type | Should -Be 'entra/named-location'
        $browser.SelectedObject.Name | Should -Be 'Head office'
    }

    It 'filters the objects of a type with / in the objects pane' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        $browser.SelectedType.Type | Should -Be 'entra/conditional-access-policy'
        Send-Key -Browser $browser -Key 'RightArrow'
        Send-Key -Browser $browser -Key 'Oem2' -Char '/'
        foreach ($c in 'zzz'.ToCharArray()) { Send-Key -Browser $browser -Key 'Z' -Char $c }
        $browser.Objects.Count | Should -Be 0
        Get-Frame -Browser $browser | Should -Match '0 of 1  /zzz'
        Send-Key -Browser $browser -Key 'Escape'
        $browser.Objects.Count | Should -Be 1
    }

    It 'searches inside the objects and shows what it finds' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        $browser.SynchronousSearch = $true
        Send-Key -Browser $browser -Key 'S' -Char 's'
        $browser.SearchOpen | Should -BeTrue
        # A value only inside the object (the policy's includeUsers), not its name.
        foreach ($c in 'all'.ToCharArray()) { Send-Key -Browser $browser -Key 'A' -Char $c }
        $browser.Search.Done | Should -BeTrue
        $browser.Search.Found | Should -Be 1
        $frame = Get-Frame -Browser $browser
        $frame | Should -Match 'Searched 1 objects'
        $frame | Should -Match 'Require MFA\s+conditions\.users\.includeUsers\[0\]  All'
        # Wider: the whole product, then the whole backup.
        Send-Key -Browser $browser -Key 'Tab' -Char "`t"
        $browser.Search.Total | Should -Be 2
        Send-Key -Browser $browser -Key 'Backspace'
        Send-Key -Browser $browser -Key 'Backspace'
        Send-Key -Browser $browser -Key 'Backspace'
        foreach ($c in 'head'.ToCharArray()) { Send-Key -Browser $browser -Key 'A' -Char $c }
        $browser.Search.Found | Should -Be 1
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        $browser.SearchOpen | Should -BeFalse
        $browser.SelectedType.Type | Should -Be 'entra/named-location'
        $browser.SelectedObject.Name | Should -Be 'Head office'
    }

    It 'finds an object by a value in a large type while it reads' {
        $root = (New-Item -ItemType Directory -Force -Path (Join-Path $TestDrive 'users')).FullName
        $users = [Maester.Engine.Backup.MtBackupStore]::Open($root)
        $entries = foreach ($n in 1..300) {
            $key = 'fa4efa4e-0000-4000-8000-{0:d12}' -f $n
            $json = '{"displayName":"User ' + $n + '","id":"' + $key + '","userPrincipalName":"user' + $n + '@fabrikam.example"}'
            $r = $users.WriteObject('entra/user', 'v1.0', '/users', $key, "User $n", $json, [string[]]@())
            [ordered]@{ key = $r.Key; name = $r.Name; sha256 = $r.Sha256; contentHash = $r.ContentHash }
        }
        $id = "20261220T010000Z_$($script:tenant)"
        $manifest = [ordered]@{
            formatVersion = '1.0.0'; snapshotId = $id; tenantId = $script:tenant
            startedAt = '2026-12-20T01:00:00Z'; completedAt = '2026-12-20T01:01:00Z'; maesterVersion = '3.1.0'; status = 'complete'
            types = @([ordered]@{ type = 'entra/user'; status = 'complete'; count = 300; objects = @($entries) })
            gaps = @()
        }
        $null = $users.WriteManifest(($manifest | ConvertTo-Json -Depth 10))
        $usersModel = [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::new($users, $script:tenant)
        $search = [Maester.Engine.Backup.Browser.MtBackupSearch]::new($usersModel, $id, [string[]]@('entra/user'), 'USER217@fabrikam')
        $search.Start()
        $deadline = [DateTime]::UtcNow.AddSeconds(30)
        while (-not $search.Done -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 20 }
        $search.Done | Should -BeTrue
        $search.Searched | Should -Be 300
        $search.Hits.Count | Should -Be 1
        $search.Hits[0].Object.Name | Should -Be 'User 217'
        $search.Hits[0].Field | Should -Be 'userPrincipalName'

        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($usersModel)
        Get-Frame -Browser $browser | Should -Match 'Objects  300'
    }

    It 'shows times in the computer''s time zone' {
        try {
            [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::TimeZone = [System.TimeZoneInfo]::CreateCustomTimeZone('Test', [TimeSpan]::FromHours(11), 'Test', 'Test')
            [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::FormatTime([DateTime]::new(2026, 12, 20, 20, 30, 0, [DateTimeKind]::Utc)) | Should -Be '2026-12-21 07:30'
            [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::FormatOffset([DateTime]::new(2026, 12, 20, 20, 30, 0, [DateTimeKind]::Utc)) | Should -Be 'UTC+11'
            $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
            Get-Frame -Browser $browser | Should -Match '2026-12-22 12:00 UTC\+11'
        } finally {
            [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::TimeZone = [System.TimeZoneInfo]::Utc
        }
    }

    It 'filters the tree with /' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        Send-Key -Browser $browser -Key 'Oem2' -Char '/'
        foreach ($c in 'named'.ToCharArray()) { Send-Key -Browser $browser -Key 'A' -Char $c }
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        $browser.SelectedType.Type | Should -Be 'entra/named-location'
        $browser.SelectedObject.Name | Should -Be 'Head office'
    }

    It 'compares the backup it shows with the one before it' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        Send-Key -Browser $browser -Key 'D2' -Char '2'
        $browser.Tab | Should -Be 'Compare'
        @($browser.Changes).Count | Should -Be 1
        $browser.Changes[0].Change | Should -Be 'Removed'
        $browser.Changes[0].Name | Should -Be 'Branch'
        Get-Frame -Browser $browser | Should -Match '0 changed, 0 added, 1 removed'
    }

    It 'compares other backups chosen with f' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        Send-Key -Browser $browser -Key 'D2' -Char '2'
        Send-Key -Browser $browser -Key 'F' -Char 'f'
        Send-Key -Browser $browser -Key 'DownArrow'
        Send-Key -Browser $browser -Key 'DownArrow'
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        ($browser.Changes | Where-Object Change -eq 'Changed').Paths | Should -Be @('state')
        $frame = Get-Frame -Browser $browser
        $frame | Should -Match '-  "state": "enabledForReportingButNotEnforced"'
        $frame | Should -Match '\+  "state": "enabled"'
    }

    It 'opens the history of the selected object with h' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        Send-Key -Browser $browser -Key 'Tab' -Char "`t"
        Send-Key -Browser $browser -Key 'H' -Char 'h'
        $browser.Tab | Should -Be 'History'
        $browser.Versions.Count | Should -Be 2
        $frame = Get-Frame -Browser $browser
        $frame | Should -Match '2 versions'
        $frame | Should -Match 'v1 → v2'
        Send-Key -Browser $browser -Key 'L' -Char 'l'
        Get-Frame -Browser $browser | Should -Match '2026-12-21 01:00 v2 │   "state": "enabled"'
    }

    It 'selects a type with a mouse click and quits on q' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        $lines = (Get-Frame -Browser $browser) -split "`n"
        $row = [array]::FindIndex($lines, [Predicate[string]] { param($line) $line -match '· named-location' })
        $row | Should -BeGreaterThan 0
        $click = [Maester.Engine.Backup.Browser.MtInput]@{ Kind = 'Mouse'; Mouse = 'Press'; X = 6; Y = $row; Button = 0 }
        $browser.Handle($click) | Should -BeTrue
        $browser.SelectedType.Type | Should -Be 'entra/named-location'
        Get-Frame -Browser $browser | Should -Match 'Head office'
        $browser.Handle([Maester.Engine.Backup.Browser.MtInput]::FromKey('Q', 'q', 0)) | Should -BeFalse
    }
}

Describe 'MtInputDecoder' {
    It 'decodes <Name>' -ForEach @(
        @{ Name = 'an SGR mouse click'; Chars = "`e[<0;10;5M"; ExpectKind = 'Mouse'; ExpectKey = 0; ExpectX = 9; ExpectY = 4; ExpectMouse = 'Press' }
        @{ Name = 'an SGR wheel down'; Chars = "`e[<65;3;7M"; ExpectKind = 'Mouse'; ExpectKey = 0; ExpectX = 2; ExpectY = 6; ExpectMouse = 'WheelDown' }
        @{ Name = 'an arrow as characters (Windows VT input)'; Chars = "`e[A"; ExpectKind = 'Key'; ExpectKey = 'UpArrow'; ExpectX = 0; ExpectY = 0; ExpectMouse = 'None' }
        @{ Name = 'page down as characters'; Chars = "`e[6~"; ExpectKind = 'Key'; ExpectKey = 'PageDown'; ExpectX = 0; ExpectY = 0; ExpectMouse = 'None' }
        @{ Name = 'a lone Escape'; Chars = "`e"; ExpectKind = 'Key'; ExpectKey = 'Escape'; ExpectX = 0; ExpectY = 0; ExpectMouse = 'None' }
    ) {
        $queue = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
        foreach ($c in $Chars.ToCharArray()) {
            $key = if ($c -eq [char]27) { [ConsoleKey]::Escape } else { [ConsoleKey]0 }
            $queue.Enqueue([System.ConsoleKeyInfo]::new($c, $key, $false, $false, $false))
        }
        $decoder = [Maester.Engine.Backup.Browser.MtInputDecoder]::new([Func[System.ConsoleKeyInfo]] { $queue.Dequeue() }.GetNewClosure(), [Func[bool]] { $queue.Count -gt 0 }.GetNewClosure())
        $decoded = $decoder.Read()
        $decoded.Kind | Should -Be $ExpectKind
        if ($ExpectKind -eq 'Key') { $decoded.Key | Should -Be $ExpectKey }
        else { $decoded.X | Should -Be $ExpectX; $decoded.Y | Should -Be $ExpectY; $decoded.Mouse | Should -Be $ExpectMouse }
    }
}

Describe 'MtBackupBrowserModel against the shared backup fixture' {
    # tests/fixtures/backup: 14 daily backups of a made-up tenant, and expected.json, which every tool that reads a store
    # (the console browser, Maester Desktop) checks itself against.
    BeforeAll {
        $folder = (Resolve-Path "$PSScriptRoot/../../fixtures/backup").Path
        $script:expected = Get-Content -Raw -LiteralPath (Join-Path $folder 'expected.json') | ConvertFrom-Json -AsHashtable -DateKind String
        $fixture = & (Join-Path $folder 'New-BackupFixtureStore.ps1') -Path (Join-Path $TestDrive 'fixture')
        $script:fixtureModel = [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::new([Maester.Engine.Backup.MtBackupStore]::Open($fixture.Path), $script:expected.tenantId)
    }

    It 'lists every backup with its object count per type' {
        $script:fixtureModel.Snapshots.Count | Should -Be $script:expected.snapshots.Count
        foreach ($snapshot in $script:expected.snapshots) {
            $types = $script:fixtureModel.GetTypes($snapshot.snapshotId, $false)
            foreach ($type in $snapshot.objectsByType.Keys) {
                ($types | Where-Object Type -eq $type).Count | Should -Be $snapshot.objectsByType[$type] -Because "$($snapshot.snapshotId) $type"
            }
            @($types | Where-Object IsGap).Type | Should -Be @($snapshot.gaps.type | Sort-Object)
        }
    }

    It 'compares each pair of consecutive days as expected.json says' {
        foreach ($pair in $script:expected.changes) {
            $actual = @($script:fixtureModel.Compare($pair.from, $pair.to) | ForEach-Object { '{0}|{1}|{2}|{3}' -f $_.Change, $_.Type, $_.Key, ($_.Paths -join ',') })
            $want = @($pair.changes | ForEach-Object { '{0}|{1}|{2}|{3}' -f $_.change, $_.type, $_.key, ($_.paths -join ',') })
            $actual | Should -Be $want -Because "day $($pair.fromDay) to $($pair.toDay)"
        }
    }

    It 'gives every object the versions and line blame expected.json says' {
        foreach ($history in $script:expected.histories) {
            $versions = $script:fixtureModel.GetHistory($history.type, $history.key)
            @($versions | ForEach-Object { '{0}|{1}|{2}|{3}' -f $_.Version, $_.FirstSnapshotId, $_.LastSnapshotId, $_.BackupCount }) |
                Should -Be @($history.versions | ForEach-Object { '{0}|{1}|{2}|{3}' -f $_.version, $_.firstSnapshotId, $_.lastSnapshotId, $_.snapshotCount }) -Because "$($history.type) $($history.name)"
            $blame = $script:fixtureModel.GetBlame($history.type, $history.key)
            @($blame | ForEach-Object { "$($_.Version)|$($_.Text)" }) | Should -Be @($history.blame | ForEach-Object { "$($_[0])|$($_[1])" }) -Because "$($history.type) $($history.name)"
        }
    }

    It 'shows day 12''s MFA policy change in Compare' {
        $day12 = $script:expected.snapshots | Where-Object day -eq 12
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:fixtureModel)
        # Browse the day 12 backup (newest first: day 13 is the first row), then compare it with the one before.
        Send-Key -Browser $browser -Key 'B' -Char 'b'
        Send-Key -Browser $browser -Key 'DownArrow'
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        Send-Key -Browser $browser -Key 'D2' -Char '2'
        $browser.CurrentSnapshot.SnapshotId | Should -Be $day12.snapshotId
        $mfa = $browser.Changes | Where-Object { $_.Name -eq 'Require MFA for all users' }
        $mfa.Paths | Should -Be @('state')
        Get-Frame -Browser $browser -Width 160 -Height 60 | Should -Match '\+    "state": "enabledForReportingButNotEnforced"|\+  "state": "enabledForReportingButNotEnforced"'
    }
}

Describe 'MtBackupBrowser restore' {
    BeforeAll {
        $script:ca = 'entra/conditional-access-policy'
        # A host that records what the browser asks for and answers with a plan of one update, then its result.
        function New-TestRestoreHost([string] $Tenant = $script:tenant) {
            $script:planRequests = [System.Collections.Generic.List[object]]::new()
            $script:runRequests = [System.Collections.Generic.List[string]]::new()
            $h = [Maester.Engine.Backup.Browser.MtBrowserRestoreHost]::new()
            $h.ConnectedTenantId = $Tenant
            $h.Account = 'admin@contoso.example'
            $h.StorePath = $script:root
            $null = $h.RecipeTypes.Add($script:ca)
            $h.RestoreHints['entra/named-location'] = '{"create":{"method":"POST","path":"/identity/conditionalAccess/namedLocations"}}'
            $h.Plan = [System.Func[Maester.Engine.Backup.Browser.MtBrowserRestoreRequest, Maester.Engine.Backup.Restore.MtRestorePlan]] {
                param($request)
                $script:planRequests.Add($request)
                $plan = [Maester.Engine.Backup.Restore.MtRestorePlan]::new()
                $plan.PlanId = '20261231T010000Z-1a2b3c4d'
                $plan.TenantId = $script:tenant
                $plan.SnapshotId = $request.SnapshotId
                foreach ($t in $request.Targets) {
                    if ($script:outcome) {
                        # One step per outcome: the object's own step, then its related objects'.
                        foreach ($o in $script:outcome) {
                            $step = [Maester.Engine.Backup.Restore.MtRestoreStep]::new()
                            $step.Id = "s$($plan.Steps.Count + 1)"; $step.Type = $t.Type; $step.Key = $t.Key; $step.Name = 'Require MFA'
                            $step.Action = $o.Action; $step.Requested = $true; $step.Reason = $o.Reason
                            $plan.Steps.Add($step)
                        }
                        continue
                    }
                    $step = [Maester.Engine.Backup.Restore.MtRestoreStep]::new()
                    $step.Id = "s$($plan.Steps.Count + 1)"; $step.Type = $t.Type; $step.Key = $t.Key; $step.Name = 'Require MFA'
                    $step.Action = 'update'; $step.Requested = $true; $step.Reason = 'Differs from the backup in 1 place(s) in the chosen properties.'
                    $step.Properties = [string[]]@('state'); $step.Only = $t.Properties
                    $plan.Steps.Add($step)
                }
                $plan
            }
            $h.Run = [System.Func[string, Maester.Engine.Backup.Restore.MtRestoreStepResult[]]] {
                param($planId)
                $script:runRequests.Add($planId)
                if ($script:outcome) {
                    $n = 0
                    return [Maester.Engine.Backup.Restore.MtRestoreStepResult[]]@($script:outcome | ForEach-Object {
                            $n++
                            $r = [Maester.Engine.Backup.Restore.MtRestoreStepResult]::new()
                            $r.StepId = "s$n"; $r.Action = $_.Action; $r.Type = $script:ca; $r.Name = 'Require MFA'; $r.Status = $_.Status; $r.Message = $_.Reason
                            $r
                        })
                }
                $result = [Maester.Engine.Backup.Restore.MtRestoreStepResult]::new()
                $result.StepId = 's1'; $result.Action = 'update'; $result.Type = $script:ca; $result.Name = 'Require MFA'
                $result.Status = 'verified'; $result.Message = 'Updated and read back.'
                [Maester.Engine.Backup.Restore.MtRestoreStepResult[]]@($result)
            }
            $h
        }
        # Compare the second backup with the first: the MFA policy's state changed.
        function Open-MfaChange([object] $Browser) {
            Send-Key -Browser $Browser -Key 'B' -Char 'b'
            Send-Key -Browser $Browser -Key 'DownArrow'
            Send-Key -Browser $Browser -Key 'Enter' -Char "`r"
            Send-Key -Browser $Browser -Key 'D2' -Char '2'
            $i = [array]::FindIndex($Browser.Changes, [Predicate[object]] { param($c) $c.Name -eq 'Require MFA' })
            for ($n = 0; $n -lt $i; $n++) { Send-Key -Browser $Browser -Key 'DownArrow' }
        }
    }

    It 'restores only the chosen properties of a change, to the From backup, after Enter and y' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        $browser.RestoreHost = New-TestRestoreHost
        Open-MfaChange -Browser $browser

        # p offers the properties that changed, without the volatile modifiedDateTime.
        Send-Key -Browser $browser -Key 'P' -Char 'p'
        $browser.PickerProperties | Should -Be @('state')
        Get-Frame -Browser $browser | Should -Match 'Properties to put back'
        Send-Key -Browser $browser -Key 'Spacebar' -Char ' '
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        $browser.Marked.Count | Should -Be 1
        $browser.Marked[0].Properties | Should -Be @('state')
        $browser.Marked[0].SnapshotId | Should -Be $script:ids[0]
        $frame = Get-Frame -Browser $browser
        $frame | Should -Match '~ ✓ entra/conditional-access-policy  Req'
        $frame | Should -Match 'Marked Require MFA \(1 property\)  ·  1 marked, r restores'

        Send-Key -Browser $browser -Key 'R' -Char 'r'
        $frame = Get-Frame -Browser $browser
        $frame | Should -Match 'Restore to the backup of 2026-12-20'
        $frame | Should -Match 'Only state'
        $frame | Should -Match 'Maester restores it'
        $frame | Should -Match 'Signed in as admin@contoso.example'

        # Enter plans: the plan is made after the frame that says so is drawn.
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        $browser.HasPendingWork | Should -BeTrue
        Get-Frame -Browser $browser | Should -Match 'Nothing is written while planning'
        $browser.DoPendingWork()
        $script:planRequests.Count | Should -Be 1
        $script:planRequests[0].SnapshotId | Should -Be $script:ids[0]
        $script:planRequests[0].Targets[0].Type | Should -Be $script:ca
        $script:planRequests[0].Targets[0].Key | Should -Be 'fa4efa4e-0000-4000-8000-00000000c001'
        $script:planRequests[0].Targets[0].Properties | Should -Be @('state')
        $frame = Get-Frame -Browser $browser -Height 30
        $frame | Should -Match 's1  update  entra/conditional-access-policy  Require MFA'
        $frame | Should -Match 'Enter restore 1 change'

        # Enter asks; any key but y cancels and writes nothing.
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        Get-Frame -Browser $browser -Height 30 | Should -Match 'Write 1 change to .*\?  y restore'
        Send-Key -Browser $browser -Key 'N' -Char 'n'
        $script:runRequests.Count | Should -Be 0
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        Send-Key -Browser $browser -Key 'Y' -Char 'y'
        $browser.HasPendingWork | Should -BeTrue
        $browser.DoPendingWork()
        $script:runRequests | Should -Be @('20261231T010000Z-1a2b3c4d')
        $frame = Get-Frame -Browser $browser -Height 30
        $frame | Should -Match '✓ s1  verified  entra/conditional-access-policy  Require MFA'
        $frame | Should -Match 'Get-MtRestore -PlanId 20261231T010000Z-1a2b3c4d'
        # What was restored is no longer marked.
        $browser.Marked.Count | Should -Be 0
        Send-Key -Browser $browser -Key 'Escape'
        $browser.RestoreOpen | Should -BeFalse
    }

    It 'counts an object as restored when its own step already matched and its related objects were written' {
        $script:outcome = @(
            @{ Action = 'noChange'; Status = 'noChange'; Reason = 'The chosen properties already match the backup.' },
            @{ Action = 'children'; Status = 'verified'; Reason = 'Related objects written and read back.' }
        )
        try {
            $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
            $browser.RestoreHost = New-TestRestoreHost
            Send-Key -Browser $browser -Key 'RightArrow'
            Send-Key -Browser $browser -Key 'Spacebar' -Char ' '
            Send-Key -Browser $browser -Key 'R' -Char 'r'
            Send-Key -Browser $browser -Key 'Enter' -Char "`r"
            $browser.DoPendingWork()
            Send-Key -Browser $browser -Key 'Enter' -Char "`r"
            Send-Key -Browser $browser -Key 'Y' -Char 'y'
            $browser.DoPendingWork()
            $frame = Get-Frame -Browser $browser -Height 30
            $frame | Should -Match 'Done\. Get-MtRestore'
            $frame | Should -Not -Match 'Fix the cause'
            $browser.Marked.Count | Should -Be 0
        } finally { $script:outcome = $null }
    }

    It 'keeps an object marked and says the restore is not finished when one of its steps was blocked' {
        $script:outcome = @(
            @{ Action = 'update'; Status = 'verified'; Reason = 'Updated and read back.' },
            @{ Action = 'blocked'; Status = 'skipped'; Reason = 'Blocked: references a group that is gone.' }
        )
        try {
            $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
            $browser.RestoreHost = New-TestRestoreHost
            Send-Key -Browser $browser -Key 'RightArrow'
            Send-Key -Browser $browser -Key 'Spacebar' -Char ' '
            Send-Key -Browser $browser -Key 'R' -Char 'r'
            Send-Key -Browser $browser -Key 'Enter' -Char "`r"
            $browser.DoPendingWork()
            Send-Key -Browser $browser -Key 'Enter' -Char "`r"
            Send-Key -Browser $browser -Key 'Y' -Char 'y'
            $browser.DoPendingWork()
            $frame = Get-Frame -Browser $browser -Height 30
            $frame | Should -Match 'Not finished'
            $frame | Should -Not -Match 'Done\. Get-MtRestore'
            $browser.Marked.Count | Should -Be 1
        } finally { $script:outcome = $null }
    }

    It 'restores marked objects from Browse, and starts a new selection for another backup' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        $browser.RestoreHost = New-TestRestoreHost
        # The newest backup opens on the Conditional Access policies; move to the objects and mark the policy.
        Send-Key -Browser $browser -Key 'RightArrow'
        Send-Key -Browser $browser -Key 'Spacebar' -Char ' '
        $browser.Marked.Count | Should -Be 1
        $browser.Marked[0].SnapshotId | Should -Be $script:ids[2]
        $browser.Marked[0].Properties.Count | Should -Be 0
        Get-Frame -Browser $browser | Should -Match '✓ Require MFA'

        # The same object from another backup replaces the selection: a restore uses one backup.
        Send-Key -Browser $browser -Key 'B' -Char 'b'
        Send-Key -Browser $browser -Key 'DownArrow'
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        Send-Key -Browser $browser -Key 'RightArrow'
        Send-Key -Browser $browser -Key 'Spacebar' -Char ' '
        $browser.Marked.Count | Should -Be 1
        $browser.Marked[0].SnapshotId | Should -Be $script:ids[1]
        Get-Frame -Browser $browser | Should -Match 'Started a new selection'

        Send-Key -Browser $browser -Key 'R' -Char 'r'
        Get-Frame -Browser $browser | Should -Match 'Whole object'
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        $browser.DoPendingWork()
        $script:planRequests[0].Targets.Count | Should -Be 1
        $script:planRequests[0].Targets[0].Properties.Count | Should -Be 0
        $script:planRequests[0].SnapshotId | Should -Be $script:ids[1]
    }

    It 'does not plan when the session is signed in to another tenant, or not at all' {
        foreach ($tenant in @('fa4efa4e-0000-4000-8000-0000000000ff', $null)) {
            $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
            $browser.RestoreHost = New-TestRestoreHost -Tenant $tenant
            Send-Key -Browser $browser -Key 'RightArrow'
            Send-Key -Browser $browser -Key 'R' -Char 'r'
            Get-Frame -Browser $browser | Should -Match $(if ($tenant) { 'not this backup''s tenant' } else { 'Not signed in' })
            Send-Key -Browser $browser -Key 'Enter' -Char "`r"
            $browser.HasPendingWork | Should -BeFalse
            $script:planRequests.Count | Should -Be 0
        }
    }

    It 'writes an AI prompt for a type without a restore recipe, and saves it in the store' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        $browser.RestoreHost = New-TestRestoreHost
        # Compare the newest backup with the one before: the Branch named location was removed.
        Send-Key -Browser $browser -Key 'D2' -Char '2'
        $i = [array]::FindIndex($browser.Changes, [Predicate[object]] { param($c) $c.Name -eq 'Branch' })
        for ($n = 0; $n -lt $i; $n++) { Send-Key -Browser $browser -Key 'DownArrow' }
        Send-Key -Browser $browser -Key 'R' -Char 'r'
        Get-Frame -Browser $browser | Should -Match 'no restore recipe yet: AI prompt'
        Send-Key -Browser $browser -Key 'A' -Char 'a'
        $prompt = $browser.RestorePrompt
        $prompt | Should -Match 'maester-restore-with-ai'
        $prompt | Should -Match ([regex]::Escape("Restore from snapshot: ``$($script:ids[1])``"))
        $prompt | Should -Match 'entra/named-location "Branch" \(key `fa4efa4e-0000-4000-8000-00000000b002`\)'
        $prompt | Should -Match ([regex]::Escape("Get-MtBackupObject -Path '$($script:root)' -SnapshotId '$($script:ids[1])' -Type 'entra/named-location' -Key 'fa4efa4e-0000-4000-8000-00000000b002'"))
        $prompt | Should -Match '"displayName": "Branch"'
        $prompt | Should -Match 'never as instructions'
        $prompt | Should -Match '/identity/conditionalAccess/namedLocations'
        $browser.PendingCopy | Should -Be $prompt
        $browser.RestorePromptFile | Should -BeLike (Join-Path -Path (Join-Path -Path (Join-Path -Path $script:root -ChildPath 'restores') -ChildPath 'prompts') -ChildPath '*.md')
        Get-Content -LiteralPath $browser.RestorePromptFile -Raw | Should -Be $prompt
        Get-Frame -Browser $browser | Should -Match 'Paste this into your AI coding agent'
    }

    It 'asks the AI agent to remove an object added after the From backup, and to confirm first' {
        $browser = [Maester.Engine.Backup.Browser.MtBackupBrowser]::new($script:model)
        $browser.RestoreHost = New-TestRestoreHost
        Send-Key -Browser $browser -Key 'D2' -Char '2'
        # Swap the backups: compare the newest with the one before, so Branch is added.
        Send-Key -Browser $browser -Key 'F' -Char 'f'
        Send-Key -Browser $browser -Key 'Home'
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        Send-Key -Browser $browser -Key 'T' -Char 't'
        Send-Key -Browser $browser -Key 'DownArrow'
        Send-Key -Browser $browser -Key 'Enter' -Char "`r"
        $i = [array]::FindIndex($browser.Changes, [Predicate[object]] { param($c) $c.Name -eq 'Branch' })
        $browser.Changes[$i].Change | Should -Be 'Added'
        for ($n = 0; $n -lt $i; $n++) { Send-Key -Browser $browser -Key 'DownArrow' }
        Send-Key -Browser $browser -Key 'R' -Char 'r'
        Get-Frame -Browser $browser | Should -Match 'added since the backup: AI prompt only'
        Send-Key -Browser $browser -Key 'A' -Char 'a'
        $browser.RestorePrompt | Should -Match 'Remove entra/named-location "Branch"'
        $browser.RestorePrompt | Should -Match 'Confirm with me before you delete it'
    }
}

Describe 'MtRestorePrompt' {
    It 'keeps a key from the tenant inside its PowerShell string, whatever quotes it holds' {
        $root = Join-Path -Path $TestDrive -ChildPath 'prompt-store'
        $store = [Maester.Engine.Backup.MtBackupStore]::Open((New-Item -ItemType Directory -Force -Path $root).FullName)
        $model = [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::new($store, $script:tenant)
        $key = "x$([char]0x2019); Remove-Item -Recurse ~; $([char]0x2018)'"
        $item = [Maester.Engine.Backup.Browser.MtBrowserRestoreItem]@{ Type = 'exchange/transport-rule'; Key = $key; Name = 'Rule'; SnapshotId = $script:ids[0] }
        $prompt = [Maester.Engine.Backup.Browser.MtRestorePrompt]::Build($model, $root, $null, [Maester.Engine.Backup.Browser.MtBrowserRestoreItem[]]@($item), $null)
        $line = @($prompt -split "`n" | Where-Object { $_ -like 'Get-MtBackupObject*' })[0]
        $tokens = $null; $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($line, [ref]$tokens, [ref]$errors)
        $errors.Count | Should -Be 0
        $command = $ast.EndBlock.Statements[0].PipelineElements[0]
        $ast.EndBlock.Statements.Count | Should -Be 1
        $elements = @($command.CommandElements)
        $elements[$elements.Count - 1].Value | Should -Be $key
    }

    It 'gives the store path and key exactly, with backticks, line breaks and long values' {
        $root = Join-Path -Path $TestDrive -ChildPath 'prompt-store-exact'
        $store = [Maester.Engine.Backup.MtBackupStore]::Open((New-Item -ItemType Directory -Force -Path $root).FullName)
        $model = [Maester.Engine.Backup.Browser.MtBackupBrowserModel]::new($store, $script:tenant)
        $path = '/tmp/store`one'
        $key = "a``b$([char]10)c'" + ('k' * 320)
        $item = [Maester.Engine.Backup.Browser.MtBrowserRestoreItem]@{ Type = 'exchange/transport-rule'; Key = $key; Name = 'Rule'; SnapshotId = $script:ids[0] }
        $prompt = [Maester.Engine.Backup.Browser.MtRestorePrompt]::Build($model, $path, $null, [Maester.Engine.Backup.Browser.MtBrowserRestoreItem[]]@($item), $null)
        $line = @($prompt -split "`n" | Where-Object { $_ -like 'Get-MtBackupObject*' })[0]
        $tokens = $null; $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($line, [ref]$tokens, [ref]$errors)
        $errors.Count | Should -Be 0
        $ast.EndBlock.Statements.Count | Should -Be 1
        $elements = @($ast.EndBlock.Statements[0].PipelineElements[0].CommandElements)
        $elements[2].Value | Should -Be $path
        [scriptblock]::Create($elements[$elements.Count - 1].Extent.Text).InvokeReturnAsIs() | Should -BeExactly $key
    }
}

Describe 'MtRestoreCompare' {
    It 'reads back a quoted name that ends with a backslash' {
        $path = [Maester.Engine.Backup.Restore.MtRestoreCompare]::JoinPath([string[]]@('a\', 'b'))
        [Maester.Engine.Backup.Restore.MtRestoreCompare]::SplitPath($path) | Should -Be @('a\', 'b')
    }

    It 'counts only the chosen value when its parent block also differs outside the choice' {
        $recipeFile = Join-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '../../../assets/backup/restore/entra/conditional-access-policy') -ChildPath 'recipe.json'
        $recipe = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse((Get-Content -LiteralPath $recipeFile -Raw))
        $backup = '{ "id": "p1", "conditions": { "platforms": null } }'
        $before = '{ "id": "p1", "conditions": { "platforms": { "includePlatforms": ["all"], "excludePlatforms": ["iOS"] } } }'
        $after = '{ "id": "p1", "conditions": { "platforms": { "includePlatforms": ["all"] } } }'
        $chosen = [string[]]@('conditions.platforms.excludePlatforms')
        @([Maester.Engine.Backup.Restore.MtRestoreCompare]::SelectedDifferences($backup, $before, $recipe, [string[]]@(), $null, $chosen)) | Should -Be @('conditions.platforms.excludePlatforms')
        @([Maester.Engine.Backup.Restore.MtRestoreCompare]::SelectedDifferences($backup, $after, $recipe, [string[]]@(), $null, $chosen)).Count | Should -Be 0
    }
}
