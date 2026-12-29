BeforeAll {
    if (-not (Get-Module Maester)) { Import-Module "$PSScriptRoot/../../Maester.psd1" -Force }

    # A share code as Maester Pro makes one, with the private key that opens what is locked to it.
    function Initialize-MtTestShareCode([string] $Name = 'Sam Lee', [string] $Email = 'sam@consulting.example') {
        $key = [System.Security.Cryptography.ECDiffieHellman]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
        $point = $key.ExportParameters($false).Q
        [byte[]] $public = @([byte]4) + $point.X + $point.Y
        $requestId = [guid]::NewGuid().ToString('n')
        $json = [ordered]@{ requestId = $requestId; key = [Convert]::ToBase64String($public); name = $Name; email = $Email } | ConvertTo-Json -Compress
        $body = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
        [pscustomobject]@{ Key = $key; Public = $public; RequestId = $requestId; Code = "MSHARE1-$body" }
    }

    function Initialize-MtTestReport([string] $Path, [hashtable] $Data) {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($Data | ConvertTo-Json -Compress -Depth 5))
        $buffer = [IO.MemoryStream]::new()
        $gzip = [IO.Compression.GZipStream]::new($buffer, [IO.Compression.CompressionLevel]::Optimal, $true)
        $gzip.Write($bytes, 0, $bytes.Length)
        $gzip.Dispose()
        $element = '<script type="application/octet-stream" id="maester-report-data" data-encoding="gzip+base64">{0}</script>' -f [Convert]::ToBase64String($buffer.ToArray())
        [IO.File]::WriteAllText($Path, "<!doctype html><html><body>Fake Contoso résumé 日本語 $element</body></html>")
    }

    # Opens a file the way Maester Pro does, written apart from the code under test.
    function Open-MtTestShare([byte[]] $File, $Code) {
        [Text.Encoding]::ASCII.GetString($File, 0, 4) | Should -BeExactly 'MSHR'
        $File[4] | Should -Be 1
        $length = ([int]$File[5] -shl 24) -bor ([int]$File[6] -shl 16) -bor ([int]$File[7] -shl 8) -bor [int]$File[8]
        $prefixLength = 9 + $length
        $header = [Text.Encoding]::UTF8.GetString($File, 9, $length) | ConvertFrom-Json -DateKind String
        [byte[]] $sender = [Convert]::FromBase64String($header.senderKey)
        $parameters = [System.Security.Cryptography.ECParameters]::new()
        $parameters.Curve = [System.Security.Cryptography.ECCurve+NamedCurves]::nistP256
        $q = [System.Security.Cryptography.ECPoint]::new()
        $q.X = [byte[]]$sender[1..32]
        $q.Y = [byte[]]$sender[33..64]
        $parameters.Q = $q
        $other = [System.Security.Cryptography.ECDiffieHellman]::Create($parameters)
        $secret = $Code.Key.DeriveRawSecretAgreement($other.PublicKey)
        $salt = [System.Security.Cryptography.SHA256]::HashData([byte[]]($sender + $Code.Public))
        $key = [System.Security.Cryptography.HKDF]::DeriveKey('SHA256', $secret, 32, $salt, [Text.Encoding]::UTF8.GetBytes("maester-desktop share v1 $($header.requestId)"))
        $size = $File.Length - $prefixLength - 28
        $plain = [byte[]]::new($size)
        $aes = [System.Security.Cryptography.AesGcm]::new($key, 16)
        $aes.Decrypt([byte[]]$File[$prefixLength..($prefixLength + 11)], [byte[]]$File[($prefixLength + 12)..($File.Length - 17)],
            [byte[]]$File[($File.Length - 16)..($File.Length - 1)], $plain, [byte[]]$File[0..($prefixLength - 1)])
        $brotli = [IO.Compression.BrotliStream]::new([IO.MemoryStream]::new($plain), [IO.Compression.CompressionMode]::Decompress)
        $content = [IO.StreamReader]::new($brotli, [Text.Encoding]::UTF8).ReadToEnd() | ConvertFrom-Json -DateKind String
        [pscustomobject]@{ Header = $header; Content = $content }
    }

    # A backup of a made-up tenant. $Setting is the JSON of its one Conditional Access policy.
    function Initialize-MtTestBackup {
        param([string] $Path, [string] $Setting = '{"displayName":"Block legacy sign-in, except Ada Byron"}', [datetime] $At = '2026-12-20T03:00:00Z', [string[]] $Skip = @(), [string] $Status = 'complete', [switch] $CloudOnly)
        $tenant = 'fa4efa4e-0000-4000-8000-000000000001'
        $id = { param($n) "fa4efa4e-0000-4000-8000-0000000000$n" }
        $store = [Maester.Engine.Backup.MtBackupStore]::Open($Path)
        $content = [ordered]@{
            'entra/user'                      = @(
                @((& $id 'a1'), 'Ada Byron', '{"id":"fa4efa4e-0000-4000-8000-0000000000a1","displayName":"Ada Byron","mailNickname":"adab","userPrincipalName":"ada.b@contoso.example","jobTitle":"Head of Ledgers","accountEnabled":true}'),
                @((& $id 'a2'), 'Grace', '{"id":"fa4efa4e-0000-4000-8000-0000000000a2","displayName":"[EXT] Grace Hopper"}'),
                @((& $id 'a3'), 'Sandy', '{"id":"fa4efa4e-0000-4000-8000-0000000000a3","displayName":"Sandy"}'),
                @((& $id 'a5'), 'Yamada', '{"id":"fa4efa4e-0000-4000-8000-0000000000a5","displayName":"佐々木太郎"}'),
                @((& $id 'a6'), 'Li Na', '{"id":"fa4efa4e-0000-4000-8000-0000000000a6","displayName":"山田　太郎"}'),
                @((& $id 'a4'), 'Payroll Desk', '{"id":"fa4efa4e-0000-4000-8000-0000000000a4","displayName":"Payroll Desk","accountEnabled":false,"assignedLicenses":[]}'))
            'entra/device'                    = @(, @((& $id 'd1'), 'ADAS-LAPTOP', '{"id":"fa4efa4e-0000-4000-8000-0000000000d1","displayName":"ADAS-LAPTOP","operatingSystem":"Windows","serialNumber":"5CG1234XYZ"}'))
            'entra/group'                     = @(, @((& $id 'c1'), 'Finance', '{"displayName":"Finance","mail":"finance@contoso.example","members":["fa4efa4e-0000-4000-8000-0000000000a1"]}'))
            'entra/application'               = @(, @((& $id 'b1'), 'Payroll Desk', '{"displayName":"Payroll Desk"}'))
            'entra/conditional-access-policy' = @(, @((& $id 'e1'), 'Policy', $Setting))
        }
        $types = foreach ($type in $content.Keys) {
            if ($type -in $Skip) { @{ type = $type; status = 'skipped'; count = 0; objects = @() }; continue }
            $objects = @(foreach ($o in $content[$type]) {
                    $ref = $store.WriteObject($type, 'v1.0', "/$type", $o[0], $o[1], $o[2], [string[]]@())
                    @{ key = $o[0]; name = $o[1]; sha256 = $ref.Sha256; contentHash = $ref.ContentHash }
                })
            $record = @{ type = $type; status = 'complete'; count = $objects.Count; objects = $objects }
            if ($CloudOnly -and $type -eq 'entra/user') { $record.scope = 'cloudOnly' }
            $record
        }
        $snapshotId = [Maester.Engine.Backup.MtBackupStore]::NewSnapshotId($At.ToUniversalTime(), $tenant)
        $manifest = @{
            formatVersion = '1.0.0'; snapshotId = $snapshotId; tenantId = $tenant; startedAt = $At.ToUniversalTime().ToString('o'); completedAt = $At.ToUniversalTime().ToString('o')
            maesterVersion = '3.1.0'; status = $Status; selection = @{ note = 'stays behind' }; types = @($types)
            gaps = @(@{ type = 'entra/group'; key = 'x'; reason = 'error'; detail = 'Could not read the groups of ada.b@contoso.example' }, @{ type = 'entra/user'; key = 'Ada Byron'; reason = 'error'; detail = 'x' })
        }
        $null = $store.WriteManifest(($manifest | ConvertTo-Json -Depth 10))
        $snapshotId
    }

    # The object of a type in an opened share, checked to be stored under its own SHA-256.
    function Get-MtTestSharedObject($Configuration, [string] $Type) {
        foreach ($entry in ($Configuration.manifest.types | Where-Object type -EQ $Type).objects) {
            $text = $Configuration.objects.($entry.sha256)
            [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant() | Should -BeExactly $entry.sha256
            ($text | ConvertFrom-Json -DateKind String).object
        }
    }
}

Describe 'Get-MtShareKeyNumber' {
    It 'Gives the number Maester Pro gives' {
        # Maester Pro's tests hold the same key and number.
        [byte[]] $key = @([byte]4) + @(1..64)
        InModuleScope Maester -Parameters @{ key = $key } { param($key) Get-MtShareKeyNumber -PublicKey $key } | Should -BeExactly '4016 6078 5833'
    }
}

Describe 'Protect-MtReport' {
    BeforeEach {
        $code = Initialize-MtTestShareCode
        $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $folder
        $report = Join-Path $folder 'TestResults.html'
        Initialize-MtTestReport -Path $report -Data @{ TenantId = 'fa4efa4e-0000-4000-8000-000000000001'; TenantName = 'Contoso'; ExecutedAt = '2027-01-05T09:15:00'; Tests = @(@{ Id = 'MT.1001' }) }
    }

    It 'Locks a report that the code opens, unchanged' {
        $result = Protect-MtReport -Path $report -ShareCode $code.Code -Confirm:$false

        [IO.Path]::GetFileName($result.Path) | Should -BeExactly 'Contoso report for Sam Lee.maestershare'
        [IO.Path]::GetDirectoryName($result.Path) | Should -Be $folder
        $opened = Open-MtTestShare -File ([IO.File]::ReadAllBytes($result.Path)) -Code $code
        $opened.Content.html | Should -BeExactly ([IO.File]::ReadAllText($report))
        $opened.Content.tenantName | Should -BeExactly 'Contoso'
        $opened.Content.tenantId | Should -Be 'fa4efa4e-0000-4000-8000-000000000001'
        $opened.Content.recipientName | Should -BeExactly 'Sam Lee'
        $opened.Content.runStartedAt | Should -BeLike '2027-01-05T09:15:00*'
        foreach ($field in 'requestId', 'fileId', 'createdAt', 'expiresAt') { $opened.Content.$field | Should -BeExactly $opened.Header.$field }
        ([datetimeoffset]$opened.Header.expiresAt - [datetimeoffset]$opened.Header.createdAt).TotalDays | Should -Be 7
        $result.CheckNumber | Should -Match '^\d{4} \d{4} \d{4}$'
        $result.SafetyNumber | Should -Match '^\d{4} \d{4} \d{4}$'
    }

    It 'Leaves nothing readable in the file' {
        $result = Protect-MtReport -Path $report -ShareCode $code.Code -Confirm:$false
        [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($result.Path)) | Should -Not -Match 'Contoso|Sam Lee|fa4efa4e'
    }

    It 'Makes a file that another code cannot open' {
        $result = Protect-MtReport -Path $report -ShareCode $code.Code -Confirm:$false
        { Open-MtTestShare -File ([IO.File]::ReadAllBytes($result.Path)) -Code (Initialize-MtTestShareCode) } | Should -Throw
    }

    It 'Accepts a code that a chat broke over several lines' {
        $wrapped = ($code.Code -split '(.{40})' | Where-Object { $_ }) -join "`r`n  "
        (Protect-MtReport -Path $report -ShareCode $wrapped -Confirm:$false).Recipient | Should -BeExactly 'Sam Lee (sam@consulting.example)'
    }

    It 'Keeps an earlier file and uses the days and folder it is given' {
        $target = Join-Path $folder 'send'
        $null = New-Item -ItemType Directory -Path $target
        $first = Protect-MtReport -Path $report -ShareCode $code.Code -ExpiresInDays 30 -OutputFolder $target -Confirm:$false
        $second = Protect-MtReport -Path $report -ShareCode $code.Code -OutputFolder $target -Confirm:$false
        $first.Path | Should -Be (Join-Path $target 'Contoso report for Sam Lee.maestershare')
        $second.Path | Should -Be (Join-Path $target 'Contoso report for Sam Lee (2).maestershare')
        [math]::Round(($first.ExpiresAt - (Get-Date)).TotalDays) | Should -Be 30
        $second.CheckNumber | Should -Not -Be $first.CheckNumber
    }

    It 'Writes nothing with -WhatIf' {
        Protect-MtReport -Path $report -ShareCode $code.Code -WhatIf | Should -BeNullOrEmpty
        Get-ChildItem $folder -Filter '*.maestershare' | Should -BeNullOrEmpty
    }

    It 'Refuses a code that is cut short or changed' {
        { Protect-MtReport -Path $report -ShareCode $code.Code.Substring(0, 60) -Confirm:$false } | Should -Throw "That isn't a share code*"
        { Protect-MtReport -Path $report -ShareCode 'hello' -Confirm:$false } | Should -Throw "That isn't a share code*"
    }

    It 'Refuses a page that is not a Maester report, and one with several tenants' {
        $page = Join-Path $folder 'page.html'
        Set-Content -Path $page -Value '<html><body>Hello</body></html>'
        { Protect-MtReport -Path $page -ShareCode $code.Code -Confirm:$false } | Should -Throw "This isn't an HTML report made by Maester*"
        Initialize-MtTestReport -Path $page -Data @{ Tenants = @(@{ TenantName = 'A' }, @{ TenantName = 'B' }) }
        { Protect-MtReport -Path $page -ShareCode $code.Code -Confirm:$false } | Should -Throw '*more than one tenant*'
    }

    It 'Locks the report alone when no backup is named' {
        $result = Protect-MtReport -Path $report -ShareCode $code.Code -Confirm:$false
        (Open-MtTestShare -File ([IO.File]::ReadAllBytes($result.Path)) -Code $code).Content.PSObject.Properties.Name | Should -Not -Contain 'configuration'
        $result.SnapshotId | Should -BeNullOrEmpty
    }

    Context 'With a backup' {
        BeforeEach {
            $store = Join-Path $folder 'store'
            function Get-Shared([hashtable] $Extra = @{}) {
                $result = Protect-MtReport -Path $report -ShareCode $code.Code -BackupPath $store -Confirm:$false @Extra
                (Open-MtTestShare -File ([IO.File]::ReadAllBytes($result.Path)) -Code $code).Content.configuration
            }
        }

        It 'Leaves users and devices out unless asked, and people out of everything else' {
            $snapshotId = Initialize-MtTestBackup -Path $store
            $shared = Get-Shared
            $shared.choice | Should -BeExactly 'withoutPeople'
            $shared.manifest.snapshotId | Should -BeExactly $snapshotId
            $shared.manifest.PSObject.Properties.Name | Should -Not -Contain 'selection'
            foreach ($type in 'entra/user', 'entra/device') {
                $left = $shared.manifest.types | Where-Object type -EQ $type
                $left.status | Should -BeExactly 'notShared'
                $left.count | Should -Be 0
                @($left.objects).Count | Should -Be 0
            }
            (Get-MtTestSharedObject $shared 'entra/conditional-access-policy').displayName | Should -BeExactly 'Block legacy sign-in, except User 1'
            (Get-MtTestSharedObject $shared 'entra/group').mail | Should -BeExactly 'finance@contoso.example'
            @($shared.manifest.gaps).Count | Should -Be 1
            $shared.manifest.gaps[0].detail | Should -BeExactly 'Could not read the groups of user-1@redacted.invalid'
            $shared | ConvertTo-Json -Depth 20 | Should -Not -Match 'Byron|Hopper|ada\.b|adab|ADAS-LAPTOP|5CG1234XYZ|Ledgers'
        }

        It 'Redacts users and devices, and keeps their settings' {
            $null = Initialize-MtTestBackup -Path $store
            $shared = Get-Shared @{ UsersAndDevices = 'Redact' }
            $shared.choice | Should -BeExactly 'redacted'
            $user = @(Get-MtTestSharedObject $shared 'entra/user')[0]
            $user.displayName | Should -BeExactly 'User 1'
            $user.userPrincipalName | Should -BeExactly 'user-1@redacted.invalid'
            $user.accountEnabled | Should -BeTrue
            $user.PSObject.Properties.Name | Should -Not -Contain 'jobTitle'
            (Get-MtTestSharedObject $shared 'entra/device').operatingSystem | Should -BeExactly 'Windows'
            $shared | ConvertTo-Json -Depth 20 | Should -Not -Match 'Byron|Hopper|ada\.b|adab|ADAS-LAPTOP|5CG1234XYZ|Ledgers'
        }

        It 'Includes the backup as it is when asked' {
            $null = Initialize-MtTestBackup -Path $store
            $shared = Get-Shared @{ UsersAndDevices = 'Include' }
            $shared.choice | Should -BeExactly 'everything'
            @(Get-MtTestSharedObject $shared 'entra/user')[0].jobTitle | Should -BeExactly 'Head of Ledgers'
            (Get-MtTestSharedObject $shared 'entra/conditional-access-policy').displayName | Should -BeExactly 'Block legacy sign-in, except Ada Byron'
        }

        # The same cases as Maester Pro's own tests, so that both redact alike.
        It 'Replaces only what names someone: <Setting>' -ForEach @(
            @{ Setting = '{"Alias":"adab","Name":"adab","Identity":"adab:\\Calendar"}'; Shared = '{"Alias":"user-1","Name":"user-1","Identity":"user-1:\\Calendar"}' }
            @{ Setting = '{"PhoneNumber":"tel:+61400000111"}'; Shared = '{"PhoneNumber":"Redacted phone number"}' }
            @{ Setting = '{"to":["https://contoso-my.sharepoint.com/personal/ada_b_contoso_example/Documents"]}'; Shared = '{"to":["https://contoso-my.sharepoint.com/personal/user-1/Documents"]}' }
            @{ Setting = '{"NotificationDialOutNumber":"0061400000111"}'; Shared = '{"NotificationDialOutNumber":"Redacted phone number"}' }
            @{ Setting = '{"description":"Call +61 400 000 111, or tel:+14255550100. Quiet at UTC+10 2026-12-20"}'; Shared = '{"description":"Call Redacted phone number, or tel:Redacted phone number. Quiet at UTC+10 2026-12-20"}' }
            @{ Setting = '{"FirstName":"Zed","LastName":"Quill"}'; Shared = '{"FirstName":"Person 1","LastName":"Person 2"}' }
            @{ Setting = '{"displayName":"Exclude [EXT] Grace Hopper on ADAS-LAPTOP"}'; Shared = '{"displayName":"Exclude User 2 on Device 1"}' }
            @{ Setting = '{"mobileOsMinimumVersion":"10.0.15063.0","name":"adab"}'; Shared = '{"mobileOsMinimumVersion":"10.0.15063.0","name":"adab"}' }
            @{ Setting = '{"key":"HKLM\\adab","file":"C:\\adab\\x","who":"CONTOSO\\adab"}'; Shared = '{"key":"HKLM\\adab","file":"C:\\adab\\x","who":"CONTOSO\\user-1"}' }
            @{ Setting = '{"displayName":"除外佐々木太郎用と山田　太郎用"}'; Shared = '{"displayName":"除外User 4用とUser 5用"}' }
            @{ Setting = '{"createdBy":{"user":{"@odata.type":"#microsoft.graph.identity","id":"x","displayName":"Zed"},"application":{"@odata.type":"#microsoft.graph.identity","id":"y","displayName":"Portal"}}}'
                Shared = '{"createdBy":{"user":{"@odata.type":"#microsoft.graph.identity","id":"x","displayName":"User 7","userPrincipalName":"user-7@redacted.invalid"},"application":{"@odata.type":"#microsoft.graph.identity","id":"y","displayName":"Portal"}}}' }
            @{ Setting = '{"grant@odata.type":"#x"}'; Shared = '{"grant@odata.type":"#x"}' }
            @{ Setting = '{"value":"YWRhLmJAY29udG9zby5leGFtcGxl","icon":"iVBORw0KGgo="}'; Shared = '{"value":"dXNlci0xQHJlZGFjdGVkLmludmFsaWQ=","icon":"iVBORw0KGgo="}' }
            @{ Setting = '{"utf16":"//4jACAAQQBkAGEAIABCAHkAcgBvAG4A"}'; Shared = '{"utf16":"//4jACAAVQBzAGUAcgAgADEA"}' }
            @{ Setting = '{"Members":["Sandy","All"],"displayName":"Sandy beach"}'; Shared = '{"Members":["User 3","All"],"displayName":"Sandy beach"}' }
            @{ Setting = '{"displayName":"Payroll Desk runner"}'; Shared = '{"displayName":"Payroll Desk runner"}' }
        ) {
            $null = Initialize-MtTestBackup -Path $store -Setting $Setting
            $object = Get-MtTestSharedObject (Get-Shared) 'entra/conditional-access-policy'
            [Maester.Engine.Backup.MtBackupJson]::Canonicalize(($object | ConvertTo-Json -Depth 10)) | Should -BeExactly ([Maester.Engine.Backup.MtBackupJson]::Canonicalize($Shared))
        }

        It 'Uses the latest whole backup, or the one named' {
            $whole = Initialize-MtTestBackup -Path $store -At '2026-12-20T03:00:00Z'
            $limited = Initialize-MtTestBackup -Path $store -At '2026-12-21T03:00:00Z' -Skip 'entra/user', 'entra/device'
            $null = Initialize-MtTestBackup -Path $store -At '2026-12-22T03:00:00Z' -Status 'failed'
            (Get-Shared).manifest.snapshotId | Should -BeExactly $whole
            (Get-Shared @{ SnapshotId = $limited; WarningAction = 'SilentlyContinue' }).manifest.snapshotId | Should -BeExactly $limited
        }

        It 'Warns that names in policies stay when the backup has no users' {
            $null = Initialize-MtTestBackup -Path $store -Skip 'entra/user', 'entra/device'
            $result = Protect-MtReport -Path $report -ShareCode $code.Code -BackupPath $store -Confirm:$false -WarningVariable warnings -WarningAction SilentlyContinue
            $result.UsersAndDevices | Should -BeExactly 'Exclude'
            ($warnings | Out-String) | Should -BeLike "*didn't read all of the tenant's users and devices*"
        }

        It 'Does not count users read without the synced ones as all users' {
            $whole = Initialize-MtTestBackup -Path $store -At '2026-12-20T03:00:00Z'
            $null = Initialize-MtTestBackup -Path $store -At '2026-12-21T03:00:00Z' -CloudOnly
            (Get-Shared -Extra @{ WarningAction = 'Stop' }).manifest.snapshotId | Should -BeExactly $whole
            Get-ChildItem (Join-Path $store 'snapshots') -Filter '20261220*' | Remove-Item
            $null = Protect-MtReport -Path $report -ShareCode $code.Code -BackupPath $store -Confirm:$false -WarningVariable warnings -WarningAction SilentlyContinue
            ($warnings | Out-String) | Should -BeLike "*didn't read all of the tenant's users. *"
        }

        It 'Notes an object file it could not read as a gap' {
            $null = Initialize-MtTestBackup -Path $store
            Get-ChildItem (Join-Path $store 'objects') -Recurse -File | Where-Object { (Get-Content $_ -Raw) -match 'Block legacy' } | Set-Content -Value 'broken'
            (Get-Shared).manifest.gaps[-1].reason | Should -BeExactly 'unreadable'
        }

        It 'Refuses a folder without a store, and leaves it as it was' {
            $empty = Join-Path $folder 'empty'
            $null = New-Item -ItemType Directory -Path $empty
            { Protect-MtReport -Path $report -ShareCode $code.Code -BackupPath $empty -Confirm:$false } | Should -Throw 'There is no backup store*'
            Get-ChildItem $empty | Should -BeNullOrEmpty
        }

        It 'Refuses a backup of another tenant' {
            $snapshotId = Initialize-MtTestBackup -Path $store
            Initialize-MtTestReport -Path $report -Data @{ TenantId = 'fa4efa4e-0000-4000-8000-000000000002'; TenantName = 'Fabrikam' }
            { Protect-MtReport -Path $report -ShareCode $code.Code -BackupPath $store -Confirm:$false } | Should -Throw "*no finished backup of the report's tenant*"
            { Protect-MtReport -Path $report -ShareCode $code.Code -BackupPath $store -SnapshotId $snapshotId -Confirm:$false } | Should -Throw "*has no backup*of the report's tenant*"
            Get-ChildItem $folder -Filter '*.maestershare' | Should -BeNullOrEmpty
        }
    }
}
