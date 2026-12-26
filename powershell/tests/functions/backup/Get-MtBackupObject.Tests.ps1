# Get-MtBackupObject with the engine seam mocked.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:Tenant = 'fa4efa4e-0000-4000-8000-000000000000'
    $script:Old = "20261220T010000Z_$($script:Tenant)"
    $script:New = "20261226T010000Z_$($script:Tenant)"
    $script:Sha = @{
        s1 = 'fa4efa4e' * 8
        s2 = 'fa4efa4f' * 8
        s3 = 'fa4efa50' * 8
        s4 = 'fa4efa51' * 8
    }

    function New-Envelope {
        param([string] $Type, [string] $Key, [string] $Name, [hashtable] $Object)
        [ordered]@{ '$maester' = [ordered]@{ type = $Type; key = $Key; name = $Name; apiVersion = 'beta' }; object = $Object } | ConvertTo-Json -Depth 10 -Compress
    }
}

Describe 'Get-MtBackupObject' {
    BeforeEach {
        $script:Manifests = @{
            $script:Old = [pscustomobject]@{
                snapshotId = $script:Old; tenantId = $script:Tenant
                types = @(
                    [pscustomobject]@{ type = 'entra/named-location'; status = 'complete'; count = 2; objects = @(
                            [pscustomobject]@{ key = 'k1'; name = 'Offices'; sha256 = $script:Sha.s1; contentHash = 'h1' }
                            [pscustomobject]@{ key = 'k9'; name = 'Old branch'; sha256 = $script:Sha.s4; contentHash = 'h9' }) }
                )
            }
            $script:New = [pscustomobject]@{
                snapshotId = $script:New; tenantId = $script:Tenant
                types = @(
                    [pscustomobject]@{ type = 'entra/named-location'; status = 'complete'; count = 2; objects = @(
                            [pscustomobject]@{ key = 'k1'; name = 'Offices'; sha256 = $script:Sha.s1; contentHash = 'h1' }
                            [pscustomobject]@{ key = 'k2'; name = 'Branch'; sha256 = $script:Sha.s2; contentHash = 'h2' }) }
                    [pscustomobject]@{ type = 'intune/device-configuration'; status = 'complete'; count = 1; objects = @(
                            [pscustomobject]@{ key = 'd1'; name = 'Windows'; sha256 = $script:Sha.s3; contentHash = 'h3' }) }
                    [pscustomobject]@{ type = 'teams/meeting-policy'; status = 'skipped'; count = 0; objects = @() }
                )
            }
        }
        $script:Objects = @{
            $script:Sha.s1 = New-Envelope -Type 'entra/named-location' -Key 'k1' -Name 'Offices' -Object @{ id = 'k1'; displayName = 'Offices'; isTrusted = $true }
            $script:Sha.s2 = New-Envelope -Type 'entra/named-location' -Key 'k2' -Name 'Branch' -Object @{ id = 'k2'; displayName = 'Branch'; isTrusted = $false }
            $script:Sha.s3 = New-Envelope -Type 'intune/device-configuration' -Key 'd1' -Name 'Windows' -Object @{ id = 'd1'; displayName = 'Windows' }
            $script:Sha.s4 = New-Envelope -Type 'entra/named-location' -Key 'k9' -Name 'Old branch' -Object @{ id = 'k9'; displayName = 'Old branch' }
        }
        Mock -ModuleName Maester Get-MtBackupStore { [pscustomobject]@{ Root = $Path } }
        Mock -ModuleName Maester Get-MtBackupSnapshot { [string[]]@($script:Old, $script:New) }
        Mock -ModuleName Maester Read-MtBackupManifest { $script:Manifests[$SnapshotId] }
        Mock -ModuleName Maester Read-MtBackupObject { $script:Objects[$Sha256] }
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000' } }
    }

    It 'reads the objects of the latest snapshot of the connected tenant, with their content' {
        $objects = @(Get-MtBackupObject -Path $TestDrive)
        Should -Invoke -ModuleName Maester Get-MtBackupSnapshot -ParameterFilter { $TenantId -eq 'fa4efa4e-0000-4000-8000-000000000000' }
        Should -Invoke -ModuleName Maester Read-MtBackupManifest -Times 1 -Exactly -ParameterFilter { $SnapshotId -eq $script:New }
        $objects.Count | Should -Be 3
        $objects[0].PSObject.TypeNames[0] | Should -Be 'Maester.BackupObjectContent'
        $objects[0].SnapshotId | Should -Be $script:New
        $objects[0].Type | Should -Be 'entra/named-location'
        $objects[0].Key | Should -Be 'k1'
        $objects[0].Name | Should -Be 'Offices'
        $objects[0].Sha256 | Should -Be $script:Sha.s1
        $objects[0].ContentHash | Should -Be 'h1'
        $objects[0].Object.displayName | Should -Be 'Offices'
        $objects[0].Object.isTrusted | Should -BeTrue
        $objects[0].Metadata.apiVersion | Should -Be 'beta'
        $objects[0].PSObject.Properties.Name | Should -Not -Contain 'Json'
    }

    It 'filters by type and name with wildcards, and by key' {
        @(Get-MtBackupObject -Path $TestDrive -Type 'entra/*').Key | Should -Be @('k1', 'k2')
        @(Get-MtBackupObject -Path $TestDrive -Name 'Win*').Key | Should -Be @('d1')
        @(Get-MtBackupObject -Path $TestDrive -Key 'K2').Name | Should -Be @('Branch')
        @(Get-MtBackupObject -Path $TestDrive -Type 'intune/*' -Key 'k1') | Should -BeNullOrEmpty
        Should -Invoke -ModuleName Maester Read-MtBackupObject -Times 4 -Exactly
    }

    It 'reads the snapshot it is given' {
        $objects = @(Get-MtBackupObject -Path $TestDrive -SnapshotId $script:Old)
        $objects.Key | Should -Be @('k1', 'k9')
        Should -Invoke -ModuleName Maester Get-MgContext -Times 0 -Exactly
    }

    It 'returns the stored JSON text with -Raw' {
        $object = Get-MtBackupObject -Path $TestDrive -Key 'k2' -Raw
        $object.Json | Should -BeExactly $script:Objects[$script:Sha.s2]
        $object.PSObject.Properties.Name | Should -Not -Contain 'Object'
        $object.Sha256 | Should -Be $script:Sha.s2
    }

    It 'uses the only tenant in the store when not connected' {
        Mock -ModuleName Maester Get-MgContext { $null }
        @(Get-MtBackupObject -Path $TestDrive).Count | Should -Be 3
    }

    It 'needs a connection or a snapshot id when the store holds several tenants' {
        Mock -ModuleName Maester Get-MgContext { $null }
        Mock -ModuleName Maester Get-MtBackupSnapshot { [string[]]@($script:New, '20261226T020000Z_fa4efa4e-0000-4000-8000-000000000001') }
        { Get-MtBackupObject -Path $TestDrive } | Should -Throw '*-SnapshotId*'
    }

    It 'says when the store has no snapshot of the tenant' {
        Mock -ModuleName Maester Get-MtBackupSnapshot { [string[]]@() }
        { Get-MtBackupObject -Path $TestDrive } | Should -Throw '*no snapshot of tenant fa4efa4e-0000-4000-8000-000000000000*'
    }

    It 'needs a backup store' {
        { Get-MtBackupObject -Path (Join-Path $TestDrive 'missing') } | Should -Throw '*no backup store*'
    }

    It 'reads the objects of rows piped from Get-MtBackup' {
        $rows = @(
            [pscustomobject]@{ SnapshotId = $script:Old; Type = 'entra/named-location'; Key = 'k9'; Name = 'Old branch'; Sha256 = $script:Sha.s4 }
            [pscustomobject]@{ SnapshotId = $script:New; Type = 'intune/device-configuration'; Key = 'd1'; Name = 'Windows'; Sha256 = $script:Sha.s3 }
        )
        $objects = @($rows | Get-MtBackupObject -Path $TestDrive)
        $objects.Key | Should -Be @('k9', 'd1')
        $objects.SnapshotId | Should -Be @($script:Old, $script:New)
        Should -Invoke -ModuleName Maester Read-MtBackupManifest -Times 2 -Exactly
    }

    It 'reads a changed object from the newer snapshot of a Compare-MtBackup row, a removed one from the older, and skips NotCompared' {
        $rows = @(
            [pscustomobject]@{ PSTypeName = 'Maester.BackupChange'; Change = 'Changed'; Type = 'entra/named-location'; Key = 'k1'; Name = 'Offices'; Paths = @('$.isTrusted'); From = $script:Old; To = $script:New }
            [pscustomobject]@{ PSTypeName = 'Maester.BackupChange'; Change = 'Removed'; Type = 'entra/named-location'; Key = 'k9'; Name = 'Old branch'; Paths = @(); From = $script:Old; To = $script:New }
            [pscustomobject]@{ PSTypeName = 'Maester.BackupChange'; Change = 'NotCompared'; Type = 'intune/device-configuration'; Key = ''; Name = ''; Paths = @(); From = $script:Old; To = $script:New }
        )
        $objects = @($rows | Get-MtBackupObject -Path $TestDrive)
        $objects.Count | Should -Be 2
        $objects[0].Key | Should -Be 'k1'
        $objects[0].SnapshotId | Should -Be $script:New
        $objects[1].Key | Should -Be 'k9'
        $objects[1].SnapshotId | Should -Be $script:Old
        $objects[1].Object.displayName | Should -Be 'Old branch'
    }

    It 'reports an object whose envelope does not match the manifest' {
        $script:Objects[$script:Sha.s2] = New-Envelope -Type 'entra/named-location' -Key 'other' -Name 'Branch' -Object @{ id = 'other' }
        $objects = @(Get-MtBackupObject -Path $TestDrive -Type 'entra/*' -ErrorVariable failures -ErrorAction SilentlyContinue)
        $objects.Key | Should -Be @('k1')
        "$failures" | Should -BeLike "*lists it as entra/named-location 'k2'*"
    }

    It 'reads an object whose JSON has names that differ only in case' {
        $script:Objects[$script:Sha.s2] = '{"$maester":{"type":"entra/named-location","key":"k2"},"object":{"id":"k2","Value":1,"value":2}}'
        $object = Get-MtBackupObject -Path $TestDrive -Key 'k2'
        $object.Object['Value'] | Should -Be 1
        $object.Object['value'] | Should -Be 2
    }
}
