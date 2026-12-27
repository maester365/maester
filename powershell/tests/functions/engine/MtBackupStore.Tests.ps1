BeforeAll {
    # Load only the engine DLL, as the other engine tests do, so these run without Maester's dependencies.
    Import-Module "$PSScriptRoot/../../../lib/Maester.Engine.dll" -Force

    $script:tenant = 'fa4efa4e-0000-4000-8000-000000000000'
    $script:otherTenant = 'fa4efa4e-0000-4000-8000-000000000001'

    function New-TestManifest {
        param(
            [string] $SnapshotId,
            [object[]] $Objects = @(),
            [string] $Type = 'entra/conditional-access-policy'
        )
        $tenantId = $SnapshotId.Substring(17)
        $manifest = [ordered]@{
            formatVersion  = '1.0.0'
            snapshotId     = $SnapshotId
            tenantId       = $tenantId
            startedAt      = '2026-12-26T01:45:00Z'
            completedAt    = '2026-12-26T01:46:10Z'
            maesterVersion = '3.1.0'
            status         = 'complete'
            types          = @(
                [ordered]@{
                    type    = $Type
                    status  = 'complete'
                    count   = $Objects.Count
                    objects = @($Objects | ForEach-Object {
                            [ordered]@{ key = $_.Key; name = $_.Name; sha256 = $_.Sha256; contentHash = $_.ContentHash }
                        })
                }
            )
            gaps           = @()
        }
        $manifest | ConvertTo-Json -Depth 10
    }

    # A manifest with several types, each @{ Type; Status; Objects }.
    function New-TestTypedManifest {
        param([string] $SnapshotId, [object[]] $Types)
        $manifest = [ordered]@{
            formatVersion = '1.0.0'; snapshotId = $SnapshotId; tenantId = $SnapshotId.Substring(17)
            startedAt = '2026-12-26T01:45:00Z'; completedAt = '2026-12-26T01:46:10Z'; maesterVersion = '3.1.0'; status = 'partial'
            types = @($Types | ForEach-Object {
                    [ordered]@{
                        type = $_.Type; status = $_.Status; count = @($_.Objects).Count
                        objects = @($_.Objects | Where-Object { $_ } | ForEach-Object {
                                [ordered]@{ key = $_.Key; name = $_.Name; sha256 = $_.Sha256; contentHash = $_.ContentHash }
                            })
                    }
                })
            gaps = @()
        }
        $manifest | ConvertTo-Json -Depth 10
    }

    function Write-TestPolicy {
        param($Store, [string] $Key, [string] $Json, [string[]] $Volatile = @('modifiedDateTime'))
        $Store.WriteObject('entra/conditional-access-policy', 'beta', '/identity/conditionalAccess/policies', $Key, "Policy $Key", $Json, $Volatile)
    }
}

Describe 'MtBackupJson.Canonicalize' {
    It 'Sorts keys by ordinal comparison at every level and keeps array order' {
        $out = [Maester.Engine.Backup.MtBackupJson]::Canonicalize('{"b":1,"a":{"z":[3,1,2],"B":true,"a":null}}')
        $out | Should -BeExactly "{`n  `"a`": {`n    `"B`": true,`n    `"a`": null,`n    `"z`": [`n      3,`n      1,`n      2`n    ]`n  },`n  `"b`": 1`n}`n"
    }

    It 'Writes LF line endings, two-space indent and one final newline' {
        $out = [Maester.Engine.Backup.MtBackupJson]::Canonicalize("{`r`n`"a`" : [ ] ,`"b`":{ }}")
        $out | Should -BeExactly "{`n  `"a`": [],`n  `"b`": {}`n}`n"
        $out | Should -Not -Match "`r"
    }

    It 'Keeps numbers exactly as written' {
        $out = [Maester.Engine.Backup.MtBackupJson]::Canonicalize('[1.10, 1e5, -0, 12345678901234567890123, 0.1000000000000000055511151231257827]')
        $out | Should -BeExactly "[`n  1.10,`n  1e5,`n  -0,`n  12345678901234567890123,`n  0.1000000000000000055511151231257827`n]`n"
    }

    It 'Writes non-ASCII text as itself and escapes only what JSON requires' {
        $out = [Maester.Engine.Backup.MtBackupJson]::Canonicalize('{"s":"caf\u00e9 \u65e5\u672c \ud83d\ude00 <&> \u0001 \"q\" \\ \/"}')
        $out | Should -BeExactly ("{`n  `"s`": `"café 日本 " + [char]::ConvertFromUtf32(0x1F600) + " <&> \u0001 \`"q\`" \\ /`"`n}`n")
    }

    It 'Is idempotent' {
        $once = [Maester.Engine.Backup.MtBackupJson]::Canonicalize('{"x":{"b":[{"d":1,"c":2}],"a":"y"}}')
        [Maester.Engine.Backup.MtBackupJson]::Canonicalize($once) | Should -BeExactly $once
    }

    It 'Sorts the arrays of strings named in sortedArrayPaths only' {
        $out = [Maester.Engine.Backup.MtBackupJson]::Canonicalize('{"members":["b","C","a"],"other":["b","a"],"mixed":["b",1]}', [string[]] @('members', 'mixed'))
        $doc = $out | ConvertFrom-Json
        $doc.members | Should -Be @('C', 'a', 'b')
        $doc.other | Should -Be @('b', 'a')
        $doc.mixed[0] | Should -Be 'b'
    }

    It 'Rejects invalid JSON and duplicate property names' {
        { [Maester.Engine.Backup.MtBackupJson]::Canonicalize('{"a":') } | Should -Throw '*not valid JSON*'
        { [Maester.Engine.Backup.MtBackupJson]::Canonicalize('{"a":1,"a":2}') } | Should -Throw '*Duplicate*'
    }
}

Describe 'MtBackupJson.ContentHash and Redact' {
    It 'Ignores volatile dotted paths through objects' {
        $a = [Maester.Engine.Backup.MtBackupJson]::ContentHash('{"id":"1","scheduleInfo":{"startDateTime":"2026-01-01","type":"x"}}', [string[]] @('scheduleInfo.startDateTime'))
        $b = [Maester.Engine.Backup.MtBackupJson]::ContentHash('{"id":"1","scheduleInfo":{"startDateTime":"2026-12-26","type":"x"}}', [string[]] @('scheduleInfo.startDateTime'))
        $c = [Maester.Engine.Backup.MtBackupJson]::ContentHash('{"id":"1","scheduleInfo":{"startDateTime":"2026-01-01","type":"y"}}', [string[]] @('scheduleInfo.startDateTime'))
        $d = [Maester.Engine.Backup.MtBackupJson]::ContentHash('{"id":"1","startDateTime":"2026-12-26","scheduleInfo":{"startDateTime":"2026-01-01","type":"x"}}', [string[]] @('scheduleInfo.startDateTime'))
        $a | Should -Be $b
        $c | Should -Not -Be $a
        $d | Should -Not -Be $a
    }

    It 'Ignores top-level volatile properties and key order' {
        $a = [Maester.Engine.Backup.MtBackupJson]::ContentHash('{"id":"1","state":"on","modifiedDateTime":"2026-01-01"}', [string[]] @('modifiedDateTime'))
        $b = [Maester.Engine.Backup.MtBackupJson]::ContentHash('{"modifiedDateTime":"2026-12-26","state":"on","id":"1"}', [string[]] @('modifiedDateTime'))
        $c = [Maester.Engine.Backup.MtBackupJson]::ContentHash('{"id":"1","state":"off","modifiedDateTime":"2026-01-01"}', [string[]] @('modifiedDateTime'))
        $a | Should -Match '^[0-9a-f]{64}$'
        $a | Should -Be $b
        $c | Should -Not -Be $a
    }

    It 'Does not ignore a nested property with a volatile name' {
        $a = [Maester.Engine.Backup.MtBackupJson]::ContentHash('{"x":{"modifiedDateTime":"1"}}', [string[]] @('modifiedDateTime'))
        $b = [Maester.Engine.Backup.MtBackupJson]::ContentHash('{"x":{"modifiedDateTime":"2"}}', [string[]] @('modifiedDateTime'))
        $a | Should -Not -Be $b
    }

    It 'Redacts matching properties at any depth, including inside arrays' {
        $json = '{"secret":"top","a":{"b":[{"Secret":{"nested":1}},{"keep":"x"}]},"unset":{"secret":null}}'
        $doc = [Maester.Engine.Backup.MtBackupJson]::Redact($json, [string[]] @('secret')) | ConvertFrom-Json
        $doc.secret | Should -Be '[redacted]'
        $doc.a.b[0].Secret | Should -Be '[redacted]'
        $doc.a.b[1].keep | Should -Be 'x'
        $doc.unset.secret | Should -BeNullOrEmpty
    }
}

Describe 'MtBackupStore' {
    BeforeEach {
        $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $script:store = [Maester.Engine.Backup.MtBackupStore]::Open($script:root)
    }

    It 'Creates the layout and keeps the repository ID on reopen' {
        foreach ($folder in 'objects', 'snapshots', 'locks') { Join-Path $script:root $folder | Should -Exist }
        $marker = Get-Content (Join-Path $script:root 'maester-backup.json') -Raw | ConvertFrom-Json
        $marker.formatVersion | Should -Be '1.0.0'
        $script:store.RepositoryId | Should -Be $marker.repositoryId
        ([Maester.Engine.Backup.MtBackupStore]::Open($script:root)).RepositoryId | Should -Be $marker.repositoryId
    }

    It 'Writes an object once and returns the same reference for the same content' {
        $first = Write-TestPolicy -Store $script:store -Key 'p1' -Json '{"id":"p1","state":"enabled"}'
        $second = Write-TestPolicy -Store $script:store -Key 'p1' -Json '{"state":"enabled","id":"p1"}'
        $first.Written | Should -BeTrue
        $second.Written | Should -BeFalse
        $second.Sha256 | Should -Be $first.Sha256
        @(Get-ChildItem (Join-Path $script:root 'objects') -Recurse -File).Count | Should -Be 1

        $path = Join-Path $script:root "objects/$($first.Sha256.Substring(0, 2))/$($first.Sha256).json"
        $bytes = [System.IO.File]::ReadAllBytes($path)
        $bytes[0] | Should -Be ([byte][char]'{')
        $hash = [System.Security.Cryptography.SHA256]::HashData($bytes)
        [Convert]::ToHexString($hash).ToLowerInvariant() | Should -Be $first.Sha256
    }

    It 'Writes the envelope with the content hash and leaves volatile changes out of it' {
        $a = Write-TestPolicy -Store $script:store -Key 'p1' -Json '{"id":"p1","modifiedDateTime":"2026-01-01"}'
        $b = Write-TestPolicy -Store $script:store -Key 'p1' -Json '{"id":"p1","modifiedDateTime":"2026-12-26"}'
        $b.Sha256 | Should -Not -Be $a.Sha256
        $b.ContentHash | Should -Be $a.ContentHash

        $envelope = $script:store.ReadObject($a.Sha256) | ConvertFrom-Json
        $envelope.'$maester'.type | Should -Be 'entra/conditional-access-policy'
        $envelope.'$maester'.apiVersion | Should -Be 'beta'
        $envelope.'$maester'.key | Should -Be 'p1'
        $envelope.'$maester'.contentHash | Should -Be $a.ContentHash
        $envelope.'$maester'.volatile | Should -Be @('modifiedDateTime')
        $envelope.object.modifiedDateTime | Should -Be '2026-01-01'
    }

    It 'Round-trips a manifest and lists it' {
        $ref = Write-TestPolicy -Store $script:store -Key 'p1' -Json '{"id":"p1"}'
        $id = "20261226T014500Z_$script:tenant"
        $path = $script:store.WriteManifest((New-TestManifest -SnapshotId $id -Objects $ref))
        $path | Should -Exist
        $read = $script:store.ReadManifest($id)
        $read | Should -BeExactly ([Maester.Engine.Backup.MtBackupJson]::Canonicalize($read))
        ($read | ConvertFrom-Json).types[0].objects[0].sha256 | Should -Be $ref.Sha256

        $info = $script:store.ListSnapshots()
        $info.Count | Should -Be 1
        $info[0].SnapshotId | Should -Be $id
        $info[0].TenantId | Should -Be $script:tenant
        $info[0].Status | Should -Be 'complete'
        $info[0].ObjectCount | Should -Be 1
        $info[0].Timestamp | Should -Be ([datetime]::new(2026, 12, 26, 1, 45, 0, [System.DateTimeKind]::Utc))
    }

    It 'Refuses to replace a manifest or list an object the store does not hold' {
        $ref = Write-TestPolicy -Store $script:store -Key 'p1' -Json '{"id":"p1"}'
        $id = "20261226T014500Z_$script:tenant"
        $null = $script:store.WriteManifest((New-TestManifest -SnapshotId $id -Objects $ref))
        { $script:store.WriteManifest((New-TestManifest -SnapshotId $id -Objects $ref)) } | Should -Throw '*already exists*'

        $missing = [pscustomobject]@{ Key = 'p2'; Name = 'x'; Sha256 = ('0' * 64); ContentHash = ('0' * 64) }
        { $script:store.WriteManifest((New-TestManifest -SnapshotId "20261226T020000Z_$script:tenant" -Objects $missing)) } | Should -Throw '*not in the store*'
        { $script:store.WriteManifest((New-TestManifest -SnapshotId "20261226T020000Z_$script:tenant" -Objects $ref, $ref)) } | Should -Throw '*twice*'
    }

    It 'Lists snapshots oldest first and filters by tenant' {
        foreach ($id in "20261226T030000Z_$script:tenant", "20261225T010000Z_$script:otherTenant", "20261226T010000Z_$script:tenant") {
            $null = $script:store.WriteManifest((New-TestManifest -SnapshotId $id))
        }
        Set-Content -LiteralPath (Join-Path $script:root 'snapshots/not-a-snapshot.json') -Value '{}'

        $script:store.ListSnapshots().SnapshotId | Should -Be @(
            "20261225T010000Z_$script:otherTenant", "20261226T010000Z_$script:tenant", "20261226T030000Z_$script:tenant")
        $script:store.ListSnapshots($script:tenant.ToUpperInvariant()).SnapshotId | Should -Be @(
            "20261226T010000Z_$script:tenant", "20261226T030000Z_$script:tenant")
    }

    It 'Lists every tenant for an empty tenant ID, as for null' {
        foreach ($id in "20261226T010000Z_$script:tenant", "20261225T010000Z_$script:otherTenant") {
            $null = $script:store.WriteManifest((New-TestManifest -SnapshotId $id))
        }
        $script:store.ListSnapshots('').SnapshotId | Should -Be @("20261225T010000Z_$script:otherTenant", "20261226T010000Z_$script:tenant")
        $script:store.ListSnapshots([NullString]::Value).SnapshotId | Should -Be @("20261225T010000Z_$script:otherTenant", "20261226T010000Z_$script:tenant")
    }

    It 'Tells whether it holds a snapshot ID' {
        $id = "20261226T010000Z_$script:tenant"
        $script:store.SnapshotExists($id) | Should -BeFalse
        $null = $script:store.WriteManifest((New-TestManifest -SnapshotId $id))
        $script:store.SnapshotExists($id) | Should -BeTrue
        $script:store.SnapshotExists("20261226T010001Z_$script:tenant") | Should -BeFalse
        { $script:store.SnapshotExists('../x') } | Should -Throw '*not a valid snapshot ID*'
    }

    It 'Holds the lock against a second run and releases it on Dispose' {
        $lock = $script:store.AcquireLock($script:tenant)
        $lockPath = Join-Path $script:root "locks/$script:tenant.lock"
        $lockPath | Should -Exist
        $held = Get-Content $lockPath -Raw | ConvertFrom-Json
        $held.pid | Should -Be $PID
        $held.host | Should -Not -BeNullOrEmpty

        { $script:store.AcquireLock($script:tenant) } | Should -Throw '*Another backup run holds the lock*'
        $other = $script:store.AcquireLock($script:otherTenant)
        $other.Dispose()

        $lock.Dispose()
        $lockPath | Should -Not -Exist
        $again = $script:store.AcquireLock($script:tenant)
        $again.Dispose()
    }

    It 'Takes over a lock older than six hours' {
        $lockPath = Join-Path $script:root "locks/$script:tenant.lock"
        $old = [datetime]::UtcNow.AddHours(-7).ToString('yyyy-MM-ddTHH:mm:ssZ')
        Set-Content -LiteralPath $lockPath -Value "{`"acquiredAt`":`"$old`",`"host`":`"elsewhere`",`"pid`":1,`"token`":`"x`"}"
        $lock = $script:store.AcquireLock($script:tenant)
        (Get-Content $lockPath -Raw | ConvertFrom-Json).pid | Should -Be $PID
        $lock.Dispose()
        $lockPath | Should -Not -Exist
    }

    It 'Rejects IDs that could name a path outside the store' {
        foreach ($bad in '../evil', "20261226T014500Z_$script:tenant/../../x", "20261226T014500Z_$($script:tenant.ToUpperInvariant())", '', 'C:\temp') {
            { $script:store.ReadManifest($bad) } | Should -Throw '*not a valid snapshot ID*'
        }
        foreach ($bad in ('../' + ('a' * 61)), ('A' * 64), ('a' * 63), '..') {
            { $script:store.ReadObject($bad) } | Should -Throw '*not a valid SHA-256*'
        }
        foreach ($bad in '../x', 'fa4efa4e-0000-4000-8000-000000000000/../a', 'contoso.onmicrosoft.com') {
            { $script:store.AcquireLock($bad) } | Should -Throw '*not a valid tenant ID*'
        }
        $manifest = (New-TestManifest -SnapshotId "20261226T014500Z_$script:tenant") -replace '"snapshotId": "[^"]+"', '"snapshotId": "../../escape"'
        { $script:store.WriteManifest($manifest) } | Should -Throw '*not a valid snapshot ID*'
        @(Get-ChildItem $TestDrive -Filter 'escape*' -Recurse).Count | Should -Be 0
    }
}

Describe 'MtBackupDiff.Compare' {
    BeforeAll {
        $script:store = [Maester.Engine.Backup.MtBackupStore]::Open((Join-Path $TestDrive 'diff'))
        $kept = Write-TestPolicy -Store $script:store -Key 'kept' -Json '{"id":"kept","state":"on","modifiedDateTime":"1"}'
        $keptTouched = Write-TestPolicy -Store $script:store -Key 'kept' -Json '{"id":"kept","state":"on","modifiedDateTime":"2"}'
        $removed = Write-TestPolicy -Store $script:store -Key 'gone' -Json '{"id":"gone"}'
        $added = Write-TestPolicy -Store $script:store -Key 'new' -Json '{"id":"new"}'
        $before = Write-TestPolicy -Store $script:store -Key 'edited' -Json (@{
                id = 'edited'; state = 'on'; modifiedDateTime = '1'; '@odata.type' = '#a'
                conditions = @{ users = @{ includeUsers = @('u1', 'u2', 'u3'); excludeUsers = @() }; platforms = $null }
            } | ConvertTo-Json -Depth 10)
        $after = Write-TestPolicy -Store $script:store -Key 'edited' -Json (@{
                id = 'edited'; state = 'off'; modifiedDateTime = '2'; '@odata.type' = '#b'
                conditions = @{ users = @{ includeUsers = @('u1', 'u2'); excludeUsers = @('x') }; locations = @{} }
            } | ConvertTo-Json -Depth 10)

        $script:fromId = "20261225T010000Z_$script:tenant"
        $script:toId = "20261226T010000Z_$script:tenant"
        $null = $script:store.WriteManifest((New-TestManifest -SnapshotId $script:fromId -Objects $kept, $removed, $before))
        $null = $script:store.WriteManifest((New-TestManifest -SnapshotId $script:toId -Objects $keptTouched, $added, $after))
        $script:changes = [Maester.Engine.Backup.MtBackupDiff]::Compare($script:store, $script:fromId, $script:toId)
    }

    It 'Reports added, removed and changed objects ordered by type and key, and skips volatile-only changes' {
        $script:changes.Key | Should -Be @('edited', 'gone', 'new')
        $script:changes.Change | Should -Be @('Changed', 'Removed', 'Added')
        $script:changes[1].ToSha256 | Should -BeNullOrEmpty
        $script:changes[2].FromSha256 | Should -BeNullOrEmpty
        $script:changes[2].Paths.Count | Should -Be 0
    }

    It 'Lists the JSON paths of the changed values without volatile properties' {
        $script:changes[0].Paths | Should -Be @(
            '["@odata.type"]'
            'conditions.locations'
            'conditions.platforms'
            'conditions.users.excludeUsers[0]'
            'conditions.users.includeUsers[2]'
            'state'
        )
    }

    It 'Returns nothing when a snapshot is compared with itself' {
        [Maester.Engine.Backup.MtBackupDiff]::Compare($script:store, $script:toId, $script:toId) | Should -BeNullOrEmpty
    }
}

Describe 'MtBackupDiff.Compare when a property became volatile between two snapshots' {
    It 'Reports no change for an object that differs only in the newly volatile property' {
        $store = [Maester.Engine.Backup.MtBackupStore]::Open((Join-Path $TestDrive 'newly-volatile'))
        # Before the catalogue made version volatile, version was in the content hash; after, it is not.
        $old = Write-TestPolicy -Store $store -Key 'p' -Json '{"id":"p","state":"on","version":3}'
        $new = Write-TestPolicy -Store $store -Key 'p' -Json '{"id":"p","state":"on","version":4}' -Volatile @('modifiedDateTime', 'version')
        $old.ContentHash | Should -Not -Be $new.ContentHash -Because 'the two envelopes name different volatile properties'
        $fromId = "20261225T010000Z_$script:tenant"
        $toId = "20261226T010000Z_$script:tenant"
        $null = $store.WriteManifest((New-TestManifest -SnapshotId $fromId -Objects $old))
        $null = $store.WriteManifest((New-TestManifest -SnapshotId $toId -Objects $new))

        [Maester.Engine.Backup.MtBackupDiff]::Compare($store, $fromId, $toId) | Should -BeNullOrEmpty
    }

    It 'Still reports a real change made in the same snapshot' {
        $store = [Maester.Engine.Backup.MtBackupStore]::Open((Join-Path $TestDrive 'newly-volatile-changed'))
        $old = Write-TestPolicy -Store $store -Key 'p' -Json '{"id":"p","state":"on","version":3}'
        $new = Write-TestPolicy -Store $store -Key 'p' -Json '{"id":"p","state":"off","version":4}' -Volatile @('modifiedDateTime', 'version')
        $fromId = "20261225T010000Z_$script:tenant"
        $toId = "20261226T010000Z_$script:tenant"
        $null = $store.WriteManifest((New-TestManifest -SnapshotId $fromId -Objects $old))
        $null = $store.WriteManifest((New-TestManifest -SnapshotId $toId -Objects $new))

        $changes = @([Maester.Engine.Backup.MtBackupDiff]::Compare($store, $fromId, $toId))
        $changes.Count | Should -Be 1
        $changes[0].Paths | Should -Be @('state')
    }
}

Describe 'MtBackupDiff.Compare with types that were not read in full' {
    BeforeAll {
        $script:store = [Maester.Engine.Backup.MtBackupStore]::Open((Join-Path $TestDrive 'status'))
        $a1 = Write-TestPolicy -Store $script:store -Key 'a1' -Json '{"id":"a1"}'
        $b1 = Write-TestPolicy -Store $script:store -Key 'b1' -Json '{"id":"b1","state":"on"}'
        $b1Edited = Write-TestPolicy -Store $script:store -Key 'b1' -Json '{"id":"b1","state":"off"}'
        $c1 = Write-TestPolicy -Store $script:store -Key 'c1' -Json '{"id":"c1"}'
        $e1 = Write-TestPolicy -Store $script:store -Key 'e1' -Json '{"id":"e1"}'
        $e2 = Write-TestPolicy -Store $script:store -Key 'e2' -Json '{"id":"e2"}'
        $h1 = Write-TestPolicy -Store $script:store -Key 'h1' -Json '{"id":"h1"}'

        $script:fromId = "20261225T010000Z_$script:tenant"
        $script:toId = "20261226T010000Z_$script:tenant"
        $null = $script:store.WriteManifest((New-TestTypedManifest -SnapshotId $script:fromId -Types @(
                    @{ Type = 'test/a-now-forbidden'; Status = 'complete'; Objects = @($a1) }
                    @{ Type = 'test/b-changed'; Status = 'complete'; Objects = @($b1) }
                    @{ Type = 'test/c-was-skipped'; Status = 'skipped'; Objects = @() }
                    @{ Type = 'test/d-skipped'; Status = 'skipped'; Objects = @() }
                    @{ Type = 'test/e-partial'; Status = 'partial'; Objects = @($e1, $e2) }
                    @{ Type = 'test/f-not-licensed'; Status = 'notLicensed'; Objects = @() }
                    @{ Type = 'test/g-forbidden'; Status = 'forbidden'; Objects = @() }
                    @{ Type = 'test/i-failed'; Status = 'failed'; Objects = @() }
                )))
        $null = $script:store.WriteManifest((New-TestTypedManifest -SnapshotId $script:toId -Types @(
                    @{ Type = 'test/a-now-forbidden'; Status = 'forbidden'; Objects = @() }
                    @{ Type = 'test/b-changed'; Status = 'complete'; Objects = @($b1Edited) }
                    @{ Type = 'test/c-was-skipped'; Status = 'complete'; Objects = @($c1) }
                    @{ Type = 'test/d-skipped'; Status = 'skipped'; Objects = @() }
                    @{ Type = 'test/e-partial'; Status = 'partial'; Objects = @($e1) }
                    @{ Type = 'test/f-not-licensed'; Status = 'notLicensed'; Objects = @() }
                    @{ Type = 'test/g-forbidden'; Status = 'forbidden'; Objects = @() }
                    @{ Type = 'test/h-new-type'; Status = 'complete'; Objects = @($h1) }
                    @{ Type = 'test/i-failed'; Status = 'complete'; Objects = @() }
                )))
        $script:changes = [Maester.Engine.Backup.MtBackupDiff]::Compare($script:store, $script:fromId, $script:toId)
    }

    It 'Gives one NotCompared row for each type not read in full on both sides, instead of its objects' {
        $script:changes.Type | Should -Be @(
            'test/a-now-forbidden', 'test/b-changed', 'test/c-was-skipped', 'test/e-partial', 'test/h-new-type', 'test/i-failed')
        $script:changes.Change | Should -Be @('NotCompared', 'Changed', 'NotCompared', 'Removed', 'NotCompared', 'NotCompared')
        $script:changes.Detail | Should -Be @(
            "complete $([char]0x2192) forbidden", $null, "skipped $([char]0x2192) complete", $null,
            "absent $([char]0x2192) complete", "failed $([char]0x2192) complete")
    }

    It 'Names both statuses of a NotCompared type, with an empty key and no paths' {
        $row = $script:changes[0]
        $row.Key | Should -BeExactly ''
        $row.FromStatus | Should -Be 'complete'
        $row.ToStatus | Should -Be 'forbidden'
        $row.Paths.Count | Should -Be 0
        $row.FromSha256 | Should -BeNullOrEmpty
    }

    It 'Reports an object missing from a partial type as Removed, since its list read succeeded' {
        $removed = $script:changes | Where-Object Type -eq 'test/e-partial'
        $removed.Key | Should -Be 'e2'
        $removed.FromStatus | Should -Be 'partial'
        $removed.ToStatus | Should -Be 'partial'
    }

    It 'Says nothing of a type skipped in both, or with the same gap in both' {
        $script:changes.Type | Should -Not -Contain 'test/d-skipped'
        $script:changes.Type | Should -Not -Contain 'test/f-not-licensed'
        $script:changes.Type | Should -Not -Contain 'test/g-forbidden'
    }
}
