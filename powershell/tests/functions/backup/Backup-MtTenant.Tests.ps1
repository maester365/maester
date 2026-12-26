# Backup-MtTenant with the engine seam mocked: no Maester.Engine.Backup types are needed. Graph is answered by
# mocks of Invoke-MtGraphRequest, so each test sets exactly the responses and errors it is about.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:CataloguePath = (Resolve-Path "$PSScriptRoot/../../fixtures/backup/catalogue").Path
    $script:TenantId = 'fa4efa4e-0000-4000-8000-000000000000'

    function script:New-TestGraphError {
        param([int] $Status, [string] $Code, [string] $Message)
        $body = @{ error = @{ code = $Code; message = $Message } } | ConvertTo-Json -Compress
        & (Get-Module Maester) { param($s, $b) New-MtGraphFixtureError -Status $s -Body $b -Method GET -Uri 'https://graph.microsoft.com/beta/x' } $Status $body
    }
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
            # The directory tier (entra/group in the test catalogue): read only with -IncludeDirectory.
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
                $script:GraphCalls.Add([pscustomobject]@{ Uri = $uri; Count = $RelativeUri.Count; ApiVersion = $ApiVersion; Query = $QueryParameters })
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

    It 'skips the directory tier without -IncludeDirectory, reads none of it, and lists it as skipped' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath

        $summary.IncludeDirectory | Should -BeFalse
        $summary.Types | Should -Be 4
        $script:Manifest.includeDirectory | Should -BeFalse
        $group = $script:Manifest.types | Where-Object type -EQ 'entra/group'
        $group.status | Should -Be 'skipped'
        $group.count | Should -Be 0
        @($script:GraphCalls | Where-Object { $_.Uri -like 'groups*' }) | Should -BeNullOrEmpty
        $script:Manifest.status | Should -Be 'complete'
    }

    It 'reads the directory tier with -IncludeDirectory: the list paged at $top, members and owners as sorted ids' {
        $summary = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -IncludeDirectory

        $summary.IncludeDirectory | Should -BeTrue
        $summary.Types | Should -Be 5
        $summary.Objects | Should -Be 8
        $summary.Status | Should -Be 'complete'
        $script:Manifest.includeDirectory | Should -BeTrue
        ($script:Manifest.types | Where-Object type -EQ 'entra/group').status | Should -Be 'complete'
        @($script:Manifest.types | Where-Object status -EQ 'skipped') | Should -BeNullOrEmpty

        $list = @($script:GraphCalls | Where-Object Uri -EQ 'groups')
        $list.Count | Should -Be 1
        $list[0].Query['$top'] | Should -Be '999'
        # The child reads are batched across the groups, then each is read on its own, at the child's page size.
        @($script:GraphCalls | Where-Object { $_.Uri -like 'groups/*/members' -and $_.Count -gt 1 }).Count | Should -Be 2
        @($script:GraphCalls | Where-Object { $_.Uri -like 'groups/*' } | ForEach-Object { $_.Query['$top'] } | Select-Object -Unique) | Should -Be @('999')

        $staff = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000a001').Json | ConvertFrom-Json -AsHashtable
        $staff.members | Should -Be @('fa4efa4e-0000-4000-8000-000000000c01', 'fa4efa4e-0000-4000-8000-000000000c03')
        $staff.owners | Should -Be @('fa4efa4e-0000-4000-8000-000000000c01')
        $admins = ($script:Written | Where-Object Key -EQ 'fa4efa4e-0000-4000-8000-00000000a002').Json | ConvertFrom-Json -AsHashtable
        $admins.members.Count | Should -Be 0
        $admins.owners.Count | Should -Be 0
        # Relationships are stored on the owning side only: no reverse edge is ever read.
        @($script:GraphCalls | Where-Object { $_.Uri -match 'memberOf|ownedObjects|transitive' }) | Should -BeNullOrEmpty
    }

    It 'warns and backs up nothing when -Type names only directory-tier types and -IncludeDirectory is not given' {
        $result = Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -Type 'entra/group' -WarningVariable warnings -WarningAction SilentlyContinue
        $result | Should -BeNullOrEmpty
        ($warnings | Out-String) | Should -BeLike '*-IncludeDirectory*'
        Should -Invoke -ModuleName Maester Write-MtBackupManifest -Times 0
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

    It 'lists the reads of the directory tier with -WhatIf -IncludeDirectory' {
        $transcript = Join-Path $TestDrive 'whatif-directory.txt'
        $null = Start-Transcript -Path $transcript -Force
        try {
            Backup-MtTenant -Path $TestDrive -CataloguePath $script:CataloguePath -IncludeDirectory -WhatIf
        } finally {
            $null = Stop-Transcript
        }
        $output = Get-Content -LiteralPath $transcript -Raw
        $output | Should -Match 'GET v1.0/groups \(large data set, paged\), then GET v1.0/groups/\{id\}/members for each object, then GET v1.0/groups/\{id\}/owners for each object'
        $output | Should -Match 'snapshot of 5 type'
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
