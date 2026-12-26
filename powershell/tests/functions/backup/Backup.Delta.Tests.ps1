# The helpers of Backup-MtTenant's delta reads: the delta link check, the parsing of a delta query, the fingerprint, the
# choice of the snapshot an incremental run starts from, and Read-MtBackupType's incremental read. Graph and the store
# are mocked; Backup-MtTenant.Delta.Tests.ps1 runs the same reads against Graph replay and the engine store.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
}

Describe 'Test-MtBackupDeltaLink' {
    It 'returns the request of a delta link on the connected endpoint' {
        InModuleScope Maester {
            $link = Test-MtBackupDeltaLink -DeltaLink 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=abc-123_x.y' -ApiVersion v1.0 -Path /groups
            $link.RelativeUri | Should -Be 'groups/delta'
            $link.QueryParameters['$deltatoken'] | Should -BeExactly 'abc-123_x.y'
        }
    }

    It 'keeps a token with = and percent-encoding as Graph wrote it' {
        InModuleScope Maester {
            $link = Test-MtBackupDeltaLink -DeltaLink 'https://graph.microsoft.com/v1.0/users/delta?$deltatoken=ab%2Bcd==' -ApiVersion v1.0 -Path /users
            $link.QueryParameters['$deltatoken'] | Should -BeExactly 'ab+cd=='
        }
    }

    It 'accepts the delta query of a national cloud on that cloud''s endpoint' {
        InModuleScope Maester {
            $link = Test-MtBackupDeltaLink -DeltaLink 'https://graph.microsoft.us/v1.0/groups/delta?$deltatoken=t' -ApiVersion v1.0 -Path /groups -GraphEndpoint 'https://graph.microsoft.us'
            $link | Should -Not -BeNullOrEmpty
        }
    }

    It 'refuses <Name>' -ForEach @(
        @{ Name = 'another host'; Link = 'https://graph.microsoft.com.evil.example/v1.0/groups/delta?$deltatoken=t' }
        @{ Name = 'a look-alike host'; Link = 'https://evil.example/v1.0/groups/delta?$deltatoken=t' }
        @{ Name = 'http'; Link = 'http://graph.microsoft.com/v1.0/groups/delta?$deltatoken=t' }
        @{ Name = 'another port'; Link = 'https://graph.microsoft.com:8443/v1.0/groups/delta?$deltatoken=t' }
        @{ Name = 'user info'; Link = 'https://user:pass@graph.microsoft.com/v1.0/groups/delta?$deltatoken=t' }
        @{ Name = 'another path'; Link = 'https://graph.microsoft.com/v1.0/users/delta?$deltatoken=t' }
        @{ Name = 'a path that climbs out'; Link = 'https://graph.microsoft.com/v1.0/groups/delta/../../me?$deltatoken=t' }
        @{ Name = 'another API version'; Link = 'https://graph.microsoft.com/beta/groups/delta?$deltatoken=t' }
        @{ Name = 'a second parameter'; Link = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=t&$select=id' }
        @{ Name = 'a skip token'; Link = 'https://graph.microsoft.com/v1.0/groups/delta?$skiptoken=t' }
        @{ Name = 'an empty token'; Link = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=' }
        @{ Name = 'a token with a space'; Link = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=a%20b' }
        @{ Name = 'a fragment'; Link = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=t#x' }
        @{ Name = 'a relative link'; Link = '/v1.0/groups/delta?$deltatoken=t' }
        @{ Name = 'no link'; Link = '' }
    ) {
        InModuleScope Maester -Parameters @{ Link = $Link } {
            Test-MtBackupDeltaLink -DeltaLink $Link -ApiVersion v1.0 -Path /groups | Should -BeNullOrEmpty
        }
    }
}

Describe 'Read-MtBackupDelta' {
    BeforeAll {
        $script:Group = [pscustomobject]@{
            type     = 'entra/group'
            source   = [pscustomobject]@{ apiVersion = 'v1.0'; path = '/groups'; select = @('id', 'displayName'); delta = [pscustomobject]@{ select = @('members', 'owners'); incremental = $true } }
            children = @()
        }
    }

    It 'adds up the members of a group over its entries, and leaves out what was taken away' {
        InModuleScope Maester -Parameters @{ Group = $script:Group } {
            Mock Invoke-MtGraphRequest {
                $DeltaLink.Value = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=next'
                '{"id":"g1","displayName":"A","members@delta":[{"@odata.type":"#microsoft.graph.user","id":"u2"},{"id":"u1"}],"owners@delta":[{"id":"u1"}]}'
                '{"id":"g2","@removed":{"reason":"changed"}}'
                '{"id":"g1","members@delta":[{"id":"u3"},{"id":"u2","@removed":{"reason":"deleted"}}]}'
                '{"id":"g3","displayName":"C"}'
            }
            $read = Read-MtBackupDelta -Entry $Group
            $read.DeltaLink | Should -Be 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=next'
            $read.Items | Should -Be 4
            @($read.Changes.Keys) | Should -Be @('g1', 'g2', 'g3')
            @($read.Changes['g1'].Children['members'].Add | Sort-Object) | Should -Be @('u1', 'u3')
            @($read.Changes['g1'].Children['members'].Remove) | Should -Be @('u2')
            @($read.Changes['g1'].Children['owners'].Add) | Should -Be @('u1')
            $read.Changes['g2'].Removed | Should -BeTrue
            $read.Changes['g3'].Removed | Should -BeFalse
            $read.Changes['g3'].Children.Count | Should -Be 0
        }
    }

    It 'asks for the list''s properties and the relationships, through the session cache' {
        InModuleScope Maester -Parameters @{ Group = $script:Group } {
            Mock Invoke-MtGraphRequest { $DeltaLink.Value = 'x' }
            $null = Read-MtBackupDelta -Entry $Group
            Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter {
                $RelativeUri -eq 'groups/delta' -and ($Select -join ',') -eq 'id,displayName,members,owners' -and $OutputType -eq 'Json' -and
                -not $DisableCache -and -not $QueryParameters
            }
        }
    }

    It 'asks only for the relationships when the entry is not incremental' {
        InModuleScope Maester {
            $entry = [pscustomobject]@{ type = 'entra/service-principal'; source = [pscustomobject]@{ apiVersion = 'v1.0'; path = '/servicePrincipals'; select = $null; delta = [pscustomobject]@{ select = @('owners') } } }
            Mock Invoke-MtGraphRequest { }
            $null = Read-MtBackupDelta -Entry $entry
            Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { $RelativeUri -eq 'servicePrincipals/delta' -and ($Select -join ',') -eq 'owners' }
        }
    }

    It 'asks only for a delta link with -Latest' {
        InModuleScope Maester -Parameters @{ Group = $script:Group } {
            Mock Invoke-MtGraphRequest { $DeltaLink.Value = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=now' }
            $read = Read-MtBackupDelta -Entry $Group -Latest
            $read.Changes.Count | Should -Be 0
            $read.DeltaLink | Should -Match 'deltatoken=now$'
            Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter { $QueryParameters['$deltatoken'] -eq 'latest' }
        }
    }

    It 'reads a delta link''s changes with only its token' {
        InModuleScope Maester -Parameters @{ Group = $script:Group } {
            Mock Invoke-MtGraphRequest { }
            $null = Read-MtBackupDelta -Entry $Group -Link @{ RelativeUri = 'groups/delta'; QueryParameters = @{ '$deltatoken' = 'abc' } }
            Should -Invoke Invoke-MtGraphRequest -Times 1 -Exactly -ParameterFilter {
                $RelativeUri -eq 'groups/delta' -and $QueryParameters['$deltatoken'] -eq 'abc' -and -not $Select
            }
        }
    }

    It 'reads a single relationship such as a manager' {
        InModuleScope Maester {
            $entry = [pscustomobject]@{ type = 'entra/user'; source = [pscustomobject]@{ apiVersion = 'v1.0'; path = '/users'; select = @('id'); delta = [pscustomobject]@{ select = @('manager'); incremental = $true } } }
            Mock Invoke-MtGraphRequest { '{"id":"u1","manager@delta":{"@odata.type":"#microsoft.graph.user","id":"m1"}}' }
            $read = Read-MtBackupDelta -Entry $entry
            @($read.Changes['u1'].Children['manager'].Add) | Should -Be @('m1')
        }
    }
}

Describe 'Get-MtBackupDeltaFingerprint' {
    It 'changes with the properties read and the cloud-only scope, and nothing else' {
        InModuleScope Maester {
            $entry = Get-MtBackupCatalogue -Type 'entra/group'
            $all = Get-MtBackupDeltaFingerprint -Entry $entry
            $all | Should -Match '^[0-9a-f]{64}$'
            Get-MtBackupDeltaFingerprint -Entry $entry | Should -Be $all
            Get-MtBackupDeltaFingerprint -Entry $entry -CloudOnly | Should -Not -Be $all
            $changed = $entry | ConvertTo-Json -Depth 20 | ConvertFrom-Json
            $changed.source.select = @($changed.source.select) + 'extra'
            Get-MtBackupDeltaFingerprint -Entry $changed | Should -Not -Be $all
        }
    }
}

Describe 'Get-MtBackupDeltaBase' {
    BeforeAll {
        $script:Tenant = 'fa4efa4e-0000-4000-8000-000000000000'
        $script:Now = [datetime]::new(2026, 12, 26, 12, 0, 0, [System.DateTimeKind]::Utc)
    }

    BeforeEach {
        $script:Manifests = [ordered]@{}
    }

    It 'starts from the newest snapshot that read the type, past one that skipped it' {
        InModuleScope Maester -Parameters @{ Tenant = $script:Tenant; Now = $script:Now } {
            $entry = Get-MtBackupCatalogue -Type 'entra/group'
            $fingerprint = Get-MtBackupDeltaFingerprint -Entry $entry
            $record = { param($Status, $Link, $Baseline = '2026-12-25T00:00:00Z') [pscustomobject]@{ type = 'entra/group'; status = $Status; delta = [pscustomobject]@{ read = 'full'; link = $Link; fingerprint = $fingerprint; baseline = $Baseline }; objects = @() } }
            $script:Manifests = [ordered]@{
                "20261225T000000Z_$Tenant" = [pscustomobject]@{ tenantId = $Tenant; types = @((& $record 'complete' 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=older')) }
                "20261226T100000Z_$Tenant" = [pscustomobject]@{ tenantId = $Tenant; types = @((& $record 'complete' 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=newer')) }
                "20261226T110000Z_$Tenant" = [pscustomobject]@{ tenantId = $Tenant; types = @([pscustomobject]@{ type = 'entra/group'; status = 'skipped'; objects = @() }) }
            }
            Mock Get-MtBackupSnapshot { [string[]]@($script:Manifests.Keys) }
            Mock Read-MtBackupManifest { $script:Manifests[$SnapshotId] }
            $cache = @{}
            $found = Get-MtBackupDeltaBase -Store 'store' -TenantId $Tenant -Entry $entry -Scope all -Fingerprint $fingerprint -ManifestCache $cache -Now $Now
            $found.Reason | Should -BeNullOrEmpty
            $found.Base.SnapshotId | Should -Be "20261226T100000Z_$Tenant"
            $found.Base.Link.QueryParameters['$deltatoken'] | Should -Be 'newer'
            $found.Base.Baseline | Should -Be '2026-12-25T00:00:00Z'
            # Read once for every type of the run.
            $cache.Count | Should -Be 2
            $null = Get-MtBackupDeltaBase -Store 'store' -TenantId $Tenant -Entry $entry -Scope all -Fingerprint $fingerprint -ManifestCache $cache -Now $Now
            Should -Invoke Read-MtBackupManifest -Times 2 -Exactly
        }
    }

    It 'reads the type in full when <Name>' -ForEach @(
        @{ Name = 'the last read of it was partial'; Status = 'partial'; Scope = 'all'; Reason = '*partial*' }
        @{ Name = 'it kept no delta link'; Link = ''; Reason = '*no delta link*' }
        @{ Name = 'the scope changed'; RunScope = 'cloudOnly'; Reason = '*another scope*' }
        @{ Name = 'the catalogue entry changed'; Fingerprint = 'other'; Reason = '*catalogue entry changed*' }
        @{ Name = 'its full read is more than seven days old'; Baseline = '2026-12-18T00:00:00Z'; Reason = '*more than 7 days*' }
        @{ Name = 'the delta link names another host'; Link = 'https://evil.example/v1.0/groups/delta?$deltatoken=x'; Reason = '*not the delta query*' }
        @{ Name = 'the snapshot is older than a delta token lives'; Taken = '20261218T000000Z'; Reason = '*last 7 days*' }
    ) {
        $parameters = @{
            Tenant = $script:Tenant; Now = $script:Now; Status = $(if ($Status) { $Status } else { 'complete' })
            Link = $(if ($null -ne $Link) { $Link } else { 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=t' })
            RunScope = $(if ($RunScope) { $RunScope } else { 'all' }); Fingerprint = $Fingerprint
            Baseline = $(if ($Baseline) { $Baseline } else { '2026-12-25T00:00:00Z' }); Taken = $(if ($Taken) { $Taken } else { '20261226T100000Z' }); Reason = $Reason
        }
        InModuleScope Maester -Parameters $parameters {
            $entry = Get-MtBackupCatalogue -Type 'entra/group'
            $runFingerprint = Get-MtBackupDeltaFingerprint -Entry $entry -CloudOnly:($RunScope -eq 'cloudOnly')
            $stored = if ($Fingerprint) { $Fingerprint } else { $runFingerprint }
            $manifest = [pscustomobject]@{ tenantId = $Tenant; types = @([pscustomobject]@{ type = 'entra/group'; status = $Status; delta = [pscustomobject]@{ read = 'full'; link = $Link; fingerprint = $stored; baseline = $Baseline }; objects = @() }) }
            $script:DeltaBaseTest = @{ Id = "$($Taken)_$Tenant"; Manifest = $manifest }
            Mock Get-MtBackupSnapshot { [string[]]@($script:DeltaBaseTest.Id) }
            Mock Read-MtBackupManifest { $script:DeltaBaseTest.Manifest }
            $found = Get-MtBackupDeltaBase -Store 'store' -TenantId $Tenant -Entry $entry -Scope $RunScope -Fingerprint $runFingerprint -Now $Now
            $found.Base | Should -BeNullOrEmpty
            $found.Reason | Should -BeLike $Reason
        }
    }

    It 'reads the type in full when no snapshot read it' {
        InModuleScope Maester -Parameters @{ Tenant = $script:Tenant; Now = $script:Now } {
            Mock Get-MtBackupSnapshot { [string[]]@() }
            $found = Get-MtBackupDeltaBase -Store 'store' -TenantId $Tenant -Entry (Get-MtBackupCatalogue -Type 'entra/group') -Scope all -Fingerprint 'f' -Now $Now
            $found.Base | Should -BeNullOrEmpty
            $found.Reason | Should -Be 'no snapshot read it'
        }
    }
}

Describe 'Read-MtBackupType with a delta query' {
    BeforeAll {
        $script:Entry = [pscustomobject]@{
            type = 'entra/group'; key = 'id'; name = 'displayName'; displayName = 'Group'
            source = [pscustomobject]@{
                kind = 'graph'; apiVersion = 'v1.0'; path = '/groups'; singleton = $false; select = @('id', 'displayName', 'onPremisesSyncEnabled'); expand = $null; filter = $null; headers = $null; top = 999
                cloudOnly = [pscustomobject]@{ filter = 'onPremisesSyncEnabled ne true'; property = 'onPremisesSyncEnabled' }
                delta = [pscustomobject]@{ select = @('members', 'owners'); incremental = $true }
            }
            children = @(
                [pscustomobject]@{ property = 'members'; path = '/groups/{id}/members'; apiVersion = 'v1.0'; select = @('id'); single = $false; ids = $true; ignoreErrors = @(); top = 999 }
                [pscustomobject]@{ property = 'owners'; path = '/groups/{id}/owners'; apiVersion = 'v1.0'; select = @('id'); single = $false; ids = $true; ignoreErrors = @(); top = 999 }
            )
        }
        # The change set of an incremental read, as Read-MtBackupDelta gives it.
        $script:NewChange = {
            param([bool] $Removed, [hashtable] $Children = @{})
            $sets = @{}
            foreach ($name in $Children.Keys) {
                $set = [pscustomobject]@{ Add = [System.Collections.Generic.HashSet[string]]::new(); Remove = [System.Collections.Generic.HashSet[string]]::new() }
                foreach ($id in @($Children[$name].Add)) { if ($id) { $null = $set.Add.Add($id) } }
                foreach ($id in @($Children[$name].Remove)) { if ($id) { $null = $set.Remove.Add($id) } }
                $sets[$name] = $set
            }
            [pscustomobject]@{ Removed = $Removed; Children = $sets }
        }
    }

    It 'takes the members and owners from the delta query and reads on its own a group it did not return' {
        InModuleScope Maester -Parameters @{ Entry = $script:Entry; NewChange = $script:NewChange } {
            $changes = [ordered]@{ g1 = (& $NewChange $false @{ members = @{ Add = 'u2', 'u1' } }); g9 = (& $NewChange $true) }
            $script:DeltaTestChanges = $changes
            Mock Read-MtBackupDelta { [pscustomobject]@{ Changes = $script:DeltaTestChanges; DeltaLink = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=1'; Items = 2 } }
            Mock Invoke-MtGraphRequest { '{"id":"g1","displayName":"One"}'; '{"id":"g2","displayName":"Two"}' }
            Mock Read-MtBackupGraphChild { $result = @{}; foreach ($key in $ParentKey) { $result[$key] = @{ Value = [System.Text.Json.Nodes.JsonArray]::new([System.Text.Json.Nodes.JsonNode]'x9'); Error = $null } }; $result }
            $read = Read-MtBackupType -Entry $Entry
            $read.Status | Should -Be 'complete'
            $read.Delta.read | Should -Be 'full'
            $read.Delta.link | Should -Match 'deltatoken=1$'
            $byKey = @{}; foreach ($object in $read.Objects) { $byKey[$object.Key] = $object.Value.ToJsonString() }
            $byKey['g1'] | Should -Be '{"id":"g1","displayName":"One","members":["u1","u2"],"owners":[]}'
            $byKey['g2'] | Should -Be '{"id":"g2","displayName":"Two","members":["x9"],"owners":["x9"]}'
            Should -Invoke Read-MtBackupGraphChild -Times 2 -Exactly -ParameterFilter { ($ParentKey -join ',') -eq 'g2' }
        }
    }

    It 'applies an incremental change set to the previous snapshot: added, changed and removed groups and members' {
        InModuleScope Maester -Parameters @{ Entry = $script:Entry; NewChange = $script:NewChange } {
            $previous = [pscustomobject]@{
                SnapshotId = 'previous'; Baseline = '2026-12-25T00:00:00Z'; Link = @{ RelativeUri = 'groups/delta'; QueryParameters = @{ '$deltatoken' = 'old' } }
                Record = [pscustomobject]@{ objects = @(
                        [pscustomobject]@{ key = 'g1'; name = 'One'; sha256 = 'sha-g1'; contentHash = 'hash-g1' }
                        [pscustomobject]@{ key = 'g2'; name = 'Two'; sha256 = 'sha-g2'; contentHash = 'hash-g2' }
                        [pscustomobject]@{ key = 'g3'; name = 'Three'; sha256 = 'sha-g3'; contentHash = 'hash-g3' }
                        [pscustomobject]@{ key = 'g5'; name = 'Five'; sha256 = 'sha-g5'; contentHash = 'hash-g5' }
                    ) }
            }
            $changes = [ordered]@{
                g1 = (& $NewChange $false @{ members = @{ Add = 'u4'; Remove = 'u2' } })
                g2 = (& $NewChange $true)
                g4 = (& $NewChange $false @{ members = @{ Add = 'u1' } })
                g5 = (& $NewChange $false)
            }
            $script:DeltaTestChanges = $changes
            Mock Read-MtBackupDelta { [pscustomobject]@{ Changes = $script:DeltaTestChanges; DeltaLink = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=new'; Items = 4 } }
            Mock Read-MtBackupGraphChild -ParameterFilter { $Child.property -eq 'object' } {
                @{
                    g1 = @{ Value = [System.Text.Json.Nodes.JsonNode]::Parse('{"id":"g1","displayName":"One renamed","onPremisesSyncEnabled":null}'); Error = $null }
                    g4 = @{ Value = [System.Text.Json.Nodes.JsonNode]::Parse('{"id":"g4","displayName":"Four","onPremisesSyncEnabled":null}'); Error = $null }
                    g5 = @{ Value = [System.Text.Json.Nodes.JsonNode]::Parse('{"id":"g5","displayName":"Five","onPremisesSyncEnabled":true}'); Error = $null }
                }
            }
            Mock Read-MtBackupGraphChild -ParameterFilter { $Child.property -ne 'object' } {
                $result = @{}; foreach ($key in $ParentKey) { $result[$key] = @{ Value = [System.Text.Json.Nodes.JsonArray]::new([System.Text.Json.Nodes.JsonNode]"$($Child.property)-of-$key"); Error = $null } }; $result
            }
            Mock Read-MtBackupObject { '{"$maester":{},"object":{"id":"g1","displayName":"One","members":["u1","u2","u3"],"owners":["u1"]}}' }
            Mock Invoke-MtGraphRequest { throw 'an incremental read makes no list read' }

            $read = Read-MtBackupType -Entry $Entry -CloudOnly -DeltaBase $previous -Store 'store'
            $read.Status | Should -Be 'complete'
            $read.Delta.read | Should -Be 'incremental'
            $read.Delta.link | Should -Match 'deltatoken=new$'
            $read.Delta.from | Should -Be 'previous'
            $read.Delta.changes | Should -Be 4
            $byKey = @{}; foreach ($object in $read.Objects) { $byKey[$object.Key] = $object.Value.ToJsonString() }
            # Changed: read again, with the previous members changed as the delta read says.
            $byKey['g1'] | Should -Be '{"id":"g1","displayName":"One renamed","onPremisesSyncEnabled":null,"members":["u1","u3","u4"],"owners":["u1"]}'
            # New to the snapshot: its children are read on their own.
            $byKey['g4'] | Should -Be '{"id":"g4","displayName":"Four","onPremisesSyncEnabled":null,"members":["members-of-g4"],"owners":["owners-of-g4"]}'
            # Removed (g2) and now synced from on-premises AD with -CloudUsersAndGroupsOnly (g5): left out.
            @($byKey.Keys | Sort-Object) | Should -Be @('g1', 'g4')
            # Unchanged: the previous snapshot's reference.
            @($read.Refs | ForEach-Object { $_.key }) | Should -Be @('g3')
            $read.Refs[0].sha256 | Should -Be 'sha-g3'
            Should -Invoke Read-MtBackupObject -Times 1 -Exactly -ParameterFilter { $Sha256 -eq 'sha-g1' }
        }
    }

    It 'reads the type in full when the delta token has expired' {
        InModuleScope Maester -Parameters @{ Entry = $script:Entry; NewChange = $script:NewChange } {
            $previous = [pscustomobject]@{ SnapshotId = 'previous'; Baseline = 'x'; Link = @{ RelativeUri = 'groups/delta'; QueryParameters = @{ '$deltatoken' = 'old' } }; Record = [pscustomobject]@{ objects = @() } }
            Mock Read-MtBackupDelta -ParameterFilter { $Link } { throw [System.InvalidOperationException]::new('410 Gone: syncStateNotFound') }
            Mock Read-MtBackupDelta -ParameterFilter { -not $Link } { [pscustomobject]@{ Changes = [ordered]@{ g1 = [pscustomobject]@{ Removed = $false; Children = @{} } }; DeltaLink = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=fresh'; Items = 1 } }
            Mock Invoke-MtGraphRequest { '{"id":"g1","displayName":"One"}' }
            $read = Read-MtBackupType -Entry $Entry -DeltaBase $previous -Store 'store'
            $read.Status | Should -Be 'complete'
            $read.Delta.read | Should -Be 'full'
            $read.Delta.link | Should -Match 'deltatoken=fresh$'
            $read.Refs.Count | Should -Be 0
            $read.Objects[0].Value.ToJsonString() | Should -Be '{"id":"g1","displayName":"One","members":[],"owners":[]}'
        }
    }

    It 'reads the children per object, and keeps no delta link, when the delta query fails' {
        InModuleScope Maester -Parameters @{ Entry = $script:Entry; NewChange = $script:NewChange } {
            Mock Read-MtBackupDelta { throw [System.InvalidOperationException]::new('403 Forbidden') }
            Mock Invoke-MtGraphRequest { '{"id":"g1","displayName":"One"}' }
            Mock Read-MtBackupGraphChild { @{ g1 = @{ Value = [System.Text.Json.Nodes.JsonArray]::new(); Error = $null } } }
            $read = Read-MtBackupType -Entry $Entry
            $read.Status | Should -Be 'complete'
            $read.Delta | Should -BeNullOrEmpty
            Should -Invoke Read-MtBackupGraphChild -Times 2 -Exactly
        }
    }
}

Describe 'Invoke-MtGraphRequest -DeltaLink' {
    It 'gives the delta link of the last page, and $null for a response without one' {
        InModuleScope Maester {
            Mock Get-MgContext { [pscustomobject]@{ Environment = 'Global'; TenantId = 'fa4efa4e-0000-4000-8000-000000000000' } }
            Mock Invoke-MtGraphRequestCache {
                if ($Uri.OriginalString -like '*skiptoken*') {
                    [pscustomobject]@{ '@odata.deltaLink' = 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=end'; value = [string[]]@('{"id":"g2"}') }
                } elseif ($Uri.OriginalString -like '*groups/delta*') {
                    [pscustomobject]@{ '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/groups/delta?$skiptoken=p2'; value = [string[]]@('{"id":"g1"}') }
                } else {
                    [pscustomobject]@{ value = [string[]]@('{"id":"x"}') }
                }
            }
            $link = 'unset'
            $items = @(Invoke-MtGraphRequest -RelativeUri 'groups/delta' -OutputType Json -DeltaLink ([ref] $link))
            $items | Should -Be @('{"id":"g1"}', '{"id":"g2"}')
            $link | Should -Be 'https://graph.microsoft.com/v1.0/groups/delta?$deltatoken=end'

            $other = 'unset'
            $null = Invoke-MtGraphRequest -RelativeUri 'users' -OutputType Json -DeltaLink ([ref] $other)
            $other | Should -BeNullOrEmpty
        }
    }
}
