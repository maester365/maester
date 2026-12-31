# The Maester Backup catalogue (docs/proposals/maester-backup.md, section 1): one JSON file per configuration type under
# powershell/assets/backup/catalogue/<service>/<name>.json, written by build/backup/New-MtBackupCatalogue.ps1. These tests
# keep every file to the schema and to the rules the schema cannot express. Regenerate the files rather than editing
# them by hand.

BeforeDiscovery {
    $script:RepoRoot = (Resolve-Path "$PSScriptRoot/../../..").Path
    $script:CatalogueFiles = @(Get-ChildItem -Path (Join-Path $script:RepoRoot 'powershell/assets/backup/catalogue') -Recurse -File -Filter '*.json' |
            Sort-Object FullName | ForEach-Object {
                @{ Path = $_.FullName; Relative = $_.FullName.Substring($script:RepoRoot.Length + 1).Replace('\', '/') }
            })
}

Describe 'Maester Backup catalogue' {
    BeforeAll {
        $script:RepoRoot = (Resolve-Path "$PSScriptRoot/../../..").Path
        $script:CatalogueRoot = Join-Path $script:RepoRoot 'powershell/assets/backup/catalogue'
        $script:SchemaFile = Join-Path $script:RepoRoot 'powershell/assets/backup/catalogue.schema.json'
        # The shared service names of the repository layout (RepositoryLayout.Tests.ps1 and website/docs/contributing.md).
        $script:ServiceNames = @(
            'ad', 'azure', 'azure-devops', 'copilot', 'copilot-studio', 'defender', 'entra', 'exchange', 'fabric', 'foundry', 'github',
            'global-secure-access', 'graph', 'intune', 'power-platform', 'purview', 'sharepoint', 'teams', 'xspm'
        )
        $script:Entries = @(Get-ChildItem -Path $script:CatalogueRoot -Recurse -File -Filter '*.json' | ForEach-Object {
                [pscustomobject]@{
                    Relative = $_.FullName.Substring($script:CatalogueRoot.Length + 1).Replace('\', '/')
                    Entry    = Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
                }
            })
    }

    It 'has a catalogue' {
        $script:Entries.Count | Should -BeGreaterThan 100
    }

    It 'validates <Relative> against catalogue.schema.json' -ForEach $script:CatalogueFiles {
        { Test-Json -Path $Path -SchemaFile (Join-Path $script:RepoRoot 'powershell/assets/backup/catalogue.schema.json') -ErrorAction Stop } |
            Should -Not -Throw
    }

    It 'writes <Relative> as UTF-8 without a byte order mark, with LF line endings and a final newline' -ForEach $script:CatalogueFiles {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should -BeFalse
        $text = [System.Text.Encoding]::UTF8.GetString($bytes)
        $text | Should -Not -Match "`r"
        $text | Should -Match "[^`n]`n$"
    }

    It 'stores each entry at catalogue/<type>.json' {
        $offenders = @($script:Entries | Where-Object { "$($_.Entry.type).json" -cne $_.Relative } | ForEach-Object { "$($_.Relative): $($_.Entry.type)" })
        $offenders | Should -BeNullOrEmpty -Because 'the file path is the type: catalogue/<service>/<name>.json'
    }

    It 'gives every entry its own type' {
        $duplicates = @($script:Entries | Group-Object { $_.Entry.type } | Where-Object Count -GT 1 | ForEach-Object Name)
        $duplicates | Should -BeNullOrEmpty
    }

    It 'names the service with a shared service name, the first part of the type' {
        $offenders = @($script:Entries | Where-Object {
                $_.Entry.service -cnotin $script:ServiceNames -or $_.Entry.type.Split('/')[0] -cne $_.Entry.service
            } | ForEach-Object { "$($_.Relative): $($_.Entry.service)" })
        $offenders | Should -BeNullOrEmpty -Because "services are named one of: $($script:ServiceNames -join ', ')"
    }

    It 'puts {id} in every child path' {
        $offenders = @(foreach ($item in $script:Entries) {
                foreach ($child in @($item.Entry.children)) { if ($child.path -notmatch '\{id\}') { "$($item.Relative): $($child.path)" } }
            })
        $offenders | Should -BeNullOrEmpty -Because '{id} is where the parent key goes'
    }

    It 'enables only the REST entries on an endpoint Backup-MtTenant reads' {
        # Read-MtBackupRestType reads Azure Resource Manager, Microsoft Fabric and the Power Platform admin API, with the
        # connection Connect-Maester -Service Azure makes; the other REST endpoints are catalogued only.
        $offenders = @($script:Entries | Where-Object {
                $_.Entry.source.kind -eq 'rest' -and $_.Entry.enabled -and $_.Entry.source.endpoint -notin 'azureResourceManager', 'fabric', 'powerPlatform'
            } | ForEach-Object Relative)
        $offenders | Should -BeNullOrEmpty -Because 'Backup-MtTenant has no transport for the other REST endpoints yet'
    }

    It 'gives a REST entry with {scope} in its path the Azure scopes it is read at, and no other entry a scope' {
        $offenders = @($script:Entries | Where-Object { $_.Entry.source.kind -eq 'rest' } | Where-Object {
                $hasPlaceholder = $_.Entry.source.path -match '\{scope\}'
                $hasScope = [bool]$_.Entry.source.PSObject.Properties['scope']
                ($hasScope -ne $hasPlaceholder -and $_.Entry.enabled) -or ($hasScope -and $_.Entry.source.endpoint -ne 'azureResourceManager')
            } | ForEach-Object Relative)
        $offenders | Should -BeNullOrEmpty -Because 'scope lists the management groups and subscriptions {scope} is read at'
    }

    It 'enables only the cmdlet entries Backup-MtTenant can read over REST' {
        # Exchange Online and Security & Compliance run any Get- cmdlet over the admin API; Teams only the cmdlets that
        # Get-MtTeamsConfigurationType knows a REST form for, and SharePoint only those Get-MtSpoRestPath knows.
        $mapFile = Join-Path $script:RepoRoot 'powershell/internal/services/teams/Get-MtTeamsConfigurationType.ps1'
        $teamsCommands = @([regex]::Matches((Get-Content -LiteralPath $mapFile -Raw), "'(Get-Cs[A-Za-z0-9]+)'\s*=") | ForEach-Object { $_.Groups[1].Value })
        $spoFile = Join-Path $script:RepoRoot 'powershell/internal/services/sharepoint/Get-MtSpoRestPath.ps1'
        $spoCommands = @([regex]::Matches((Get-Content -LiteralPath $spoFile -Raw), "'(Get-[A-Za-z0-9]+)'\s*=") | ForEach-Object { $_.Groups[1].Value })
        $offenders = @($script:Entries | Where-Object { $_.Entry.source.kind -eq 'cmdlet' -and $_.Entry.enabled } | Where-Object {
                $source = $_.Entry.source
                $source.endpoint -notin 'exchange', 'compliance', 'teams', 'sharepoint' -or $source.command -notmatch '^Get-' -or
                ($source.endpoint -eq 'teams' -and $source.command -notin $teamsCommands) -or
                ($source.endpoint -eq 'sharepoint' -and $source.command -notin $spoCommands)
            } | ForEach-Object Relative)
        $offenders | Should -BeNullOrEmpty -Because 'an enabled cmdlet entry is read over REST, which needs a Get- cmdlet on an endpoint Backup-MtTenant reads'
    }

    It 'asks only for read permissions in enabled Graph entries' {
        # Get-MtGraphScope -Backup requests these permissions for a sign-in, so a backup never asks for one that can change data.
        $offenders = @($script:Entries | Where-Object { $_.Entry.enabled -and $_.Entry.source.kind -eq 'graph' } | ForEach-Object {
                $entry = $_
                @($entry.Entry.permissions) | Where-Object { $_ -match 'ReadWrite' -or $_ -notmatch '^[\w-]+\.Read(Basic)?(\.[\w-]+)*$' } |
                    ForEach-Object { "$($entry.Relative): $_" }
            })
        $offenders | Should -BeNullOrEmpty -Because 'a backup only reads; use the read permission Graph offers for the same data'
    }

    It 'gives a singleton an empty key and every other entry a key' {
        $offenders = @($script:Entries | Where-Object { [bool]$_.Entry.source.singleton -ne ($_.Entry.key -eq '') } | ForEach-Object Relative)
        $offenders | Should -BeNullOrEmpty
    }

    It 'gives Graph entries a path relative to the API version root' {
        $offenders = @($script:Entries | Where-Object { $_.Entry.source.kind -eq 'graph' -and $_.Entry.source.path -match '^/(beta|v1\.0)/|^https?:' } | ForEach-Object Relative)
        $offenders | Should -BeNullOrEmpty
    }

    It 'reads each Graph path once' {
        $duplicates = @($script:Entries | Where-Object { $_.Entry.source.kind -eq 'graph' } |
                Group-Object { "$($_.Entry.source.path.ToLowerInvariant())|$($_.Entry.source.filter)" } | Where-Object Count -GT 1 | ForEach-Object Name)
        $duplicates | Should -BeNullOrEmpty -Because 'resources that read the same endpoint share one entry'
    }

    It 'names each Microsoft365DSC resource in one entry at most' {
        $duplicates = @($script:Entries | ForEach-Object { $_.Entry.m365dsc } | Group-Object | Where-Object Count -GT 1 | ForEach-Object Name)
        # A resource that reads several endpoints is named by each of their entries.
        $multi = @('O365OrgSettings', 'O365PeopleSettings', 'O365SearchAndIntelligenceConfigurations', 'SPORetentionLabelsSettings', 'SPOTenantSettings', 'ODSettings')
        @($duplicates | Where-Object { $_ -notin $multi }) | Should -BeNullOrEmpty
    }

    It 'says where an entry was learned from Microsoft365DSC exactly when it names a resource' {
        $offenders = @($script:Entries | Where-Object { ('m365dsc' -in $_.Entry.learnedFrom) -ne ([bool]@($_.Entry.m365dsc).Count) } | ForEach-Object Relative)
        $offenders | Should -BeNullOrEmpty
    }

    It 'catalogues the large data sets in the directory tier, enabled and read in pages of 999' {
        # Backup-MtTenant reads a directory-tier entry only with -All, or -Type with its category or type.
        foreach ($type in 'entra/user', 'entra/group', 'entra/service-principal', 'entra/application', 'entra/device', 'entra/oauth2-permission-grant') {
            $entry = ($script:Entries | Where-Object { $_.Entry.type -eq $type }).Entry
            $entry | Should -Not -BeNullOrEmpty -Because "$type is a large data set of the directory tier"
            $entry.tier | Should -Be 'directory' -Because $type
            $entry.enabled | Should -BeTrue -Because $type
            $entry.source.top | Should -Be 999 -Because $type
        }
    }

    It 'gives every directory-tier entry the category Backup-MtTenant -Type names it by, and no config-tier entry one' {
        $expected = [ordered]@{
            'entra/user'                           = 'Users'
            'entra/group'                          = 'Groups'
            'entra/group-pim-assignment-schedule'  = 'Groups'
            'entra/group-pim-eligibility-schedule' = 'Groups'
            'entra/service-principal'              = 'ServicePrincipals'
            'entra/application'                    = 'Applications'
            'entra/device'                         = 'Devices'
            'entra/oauth2-permission-grant'        = 'PermissionGrants'
        }
        foreach ($type in $expected.Keys) {
            ($script:Entries | Where-Object { $_.Entry.type -eq $type }).Entry.category | Should -BeExactly $expected[$type] -Because $type
        }
        @($script:Entries | Where-Object { $_.Entry.tier -eq 'directory' -and -not $_.Entry.category } | ForEach-Object Relative) | Should -BeNullOrEmpty
        @($script:Entries | Where-Object { $_.Entry.tier -ne 'directory' -and $_.Entry.PSObject.Properties['category'] } | ForEach-Object Relative) | Should -BeNullOrEmpty
        # Config is the config tier's name in -Type, so no large data set takes it.
        @($script:Entries | Where-Object { $_.Entry.category -eq 'Config' } | ForEach-Object Relative) | Should -BeNullOrEmpty
    }

    It 'tells -CloudUsersAndGroupsOnly how to leave out the synced users and groups, and only them' {
        @($script:Entries | Where-Object { $_.Entry.source.cloudOnly } | ForEach-Object { $_.Entry.type } | Sort-Object) | Should -Be @('entra/group', 'entra/user')
        # Groups: Graph filters them, so a synced group's members and owners are never read.
        ($script:Entries | Where-Object { $_.Entry.type -eq 'entra/group' }).Entry.source.cloudOnly.filter | Should -Be 'onPremisesSyncEnabled ne true'
        # Users: Graph rejects that filter with $expand=manager, so they are left out by a property they are read with.
        $user = ($script:Entries | Where-Object { $_.Entry.type -eq 'entra/user' }).Entry
        $user.source.cloudOnly.property | Should -Be 'onPremisesSyncEnabled'
        @($user.source.select) | Should -Contain 'onPremisesSyncEnabled'
        @($user.source.expand) | Should -Contain 'manager($select=id)'
    }

    It 'reads the members and owners of groups, and the owners of apps and service principals, with a delta query' {
        $expected = [ordered]@{
            'entra/group'             = @('members', 'owners')
            'entra/service-principal' = @('owners')
            'entra/application'       = @('owners')
            'entra/user'              = @('manager')
        }
        @($script:Entries | Where-Object { $_.Entry.source.delta } | ForEach-Object { $_.Entry.type } | Sort-Object) | Should -Be @($expected.Keys | Sort-Object)
        foreach ($type in $expected.Keys) {
            $entry = ($script:Entries | Where-Object { $_.Entry.type -eq $type }).Entry
            @($entry.source.delta.select) | Should -Be $expected[$type] -Because $type
            # A relationship read from the delta query is stored as sorted ids, as Graph returns only the ids.
            foreach ($child in @($entry.children | Where-Object { @($entry.source.delta.select) -contains $_.property })) {
                $child.ids | Should -BeTrue -Because "$type $($child.property) comes from the delta query"
            }
        }
    }

    It 'reads only users and groups incrementally, which list the properties the delta query tracks' {
        $incremental = @($script:Entries | Where-Object { $_.Entry.source.delta.incremental -eq $true })
        @($incremental | ForEach-Object { $_.Entry.type } | Sort-Object) | Should -Be @('entra/group', 'entra/user')
        foreach ($item in $incremental) {
            # Without $select a delta query tracks only some properties (service principals and apps), so the entry needs one.
            @($item.Entry.source.select) | Should -Not -BeNullOrEmpty -Because $item.Entry.type
            # A changed object is read again by its id, without the cloud-only filter: the property says whether it is synced.
            if ($item.Entry.source.cloudOnly) { $item.Entry.source.cloudOnly.property | Should -Be 'onPremisesSyncEnabled' -Because $item.Entry.type }
        }
    }

    It 'keeps the users, groups and devices of the directory tier to their configuration with $select' {
        foreach ($type in 'entra/user', 'entra/group', 'entra/device') {
            $select = @(($script:Entries | Where-Object { $_.Entry.type -eq $type }).Entry.source.select)
            $select | Should -Contain 'id'
            # Activity and sync times change on their own; they are not configuration.
            @($select | Where-Object { $_ -match 'signInActivity|lastPasswordChange|LastSyncDateTime|approximateLastSignIn' }) | Should -BeNullOrEmpty -Because $type
        }
    }

    It 'stores a group''s members and owners, and the owners of apps and service principals, as sorted ids' {
        $group = ($script:Entries | Where-Object { $_.Entry.type -eq 'entra/group' }).Entry
        foreach ($property in 'members', 'owners') {
            $child = @($group.children | Where-Object property -EQ $property)
            $child.Count | Should -Be 1
            $child[0].ids | Should -BeTrue
            $child[0].top | Should -Be 999
            $child[0].path | Should -Be "/groups/{id}/$property"
        }
        foreach ($type in 'entra/service-principal', 'entra/application') {
            $owners = @(($script:Entries | Where-Object { $_.Entry.type -eq $type }).Entry.children | Where-Object property -EQ 'owners')
            $owners.Count | Should -Be 1 -Because $type
            $owners[0].ids | Should -BeTrue -Because $type
        }
    }

    It 'never reads the reverse side of a relationship' {
        # Each relationship is stored once, on the side that owns it (a group's members); memberOf, ownedObjects and
        # transitive membership follow from the snapshot.
        $offenders = @(foreach ($item in $script:Entries) {
                $paths = @($item.Entry.source.path) + @($item.Entry.children | ForEach-Object { $_.path })
                foreach ($path in $paths) { if ($path -match '(?i)/(memberOf|transitiveMemberOf|transitiveMembers|ownedObjects|ownedDevices|registeredDevices|directReports|appRoleAssignments)(/|$)') { "$($item.Relative): $path" } }
            })
        $offenders | Should -BeNullOrEmpty
    }

    It 'reads by keys only in a Graph entry that is not a singleton, with no filter or expand' {
        # keys is for an API with no list operation: each key is read as path/{key}, so a list query option means nothing.
        $offenders = @($script:Entries | Where-Object { $_.Entry.source.PSObject.Properties['keys'] } | Where-Object {
                $_.Entry.source.kind -ne 'graph' -or $_.Entry.source.singleton -or $_.Entry.source.filter -or $_.Entry.source.expand -or @($_.Entry.children).Count
            } | ForEach-Object Relative)
        $offenders | Should -BeNullOrEmpty
    }

    It 'reads <Type> the way Graph accepts it' -ForEach @(
        # Graph answers 400 without the filter.
        @{ Type = 'entra/role-management-alert-configuration'; Check = { param($e) $e.source.filter -eq "scopeId eq '/' and scopeType eq 'DirectoryRole'" } }
        # The list rejects $expand=items (400): the items are a child read for each policy set.
        @{ Type = 'intune/policy-sets'; Check = { param($e) -not $e.source.expand -and @($e.children | Where-Object { $_.property -eq 'items' -and $_.path -eq '/deviceAppManagement/policySets/{id}/items' }).Count -eq 1 } }
        # 404 NotFound when TLS inspection was never set up: not configured, not a gap.
        @{ Type = 'global-secure-access/tls-certificate'; Check = { param($e) @($e.source.ignoreErrors) -contains '404 NotFound' } }
        # Azure AD B2C APIs answer a tenant that is not a B2C tenant with an AADB2C error: not configured, not a gap.
        @{ Type = 'entra/authentication-events-flow'; Check = { param($e) @($e.source.ignoreErrors) -contains '403 AADB2C' } }
        @{ Type = 'entra/b2c-authentication-methods-policy'; Check = { param($e) @($e.source.ignoreErrors) -contains '403 AADB2C' } }
        @{ Type = 'entra/identity-api-connector'; Check = { param($e) @($e.source.ignoreErrors) -contains '400 AADB2C99039' } }
        # Windows 365 answers 403 accessDenied to a tenant with no Windows 365 licence, even with CloudPC.Read.All.
        @{ Type = 'intune/alert-rule-windows365'; Check = { param($e) @($e.source.notLicensedErrors) -contains '403 accessDenied' } }
        @{ Type = 'intune/azure-network-connection-windows365'; Check = { param($e) @($e.source.notLicensedErrors) -contains '403 accessDenied' } }
        @{ Type = 'intune/cloud-provisioning-policy-windows365'; Check = { param($e) @($e.source.notLicensedErrors) -contains '403 accessDenied' } }
        @{ Type = 'intune/role-assignment-windows365'; Check = { param($e) @($e.source.notLicensedErrors) -contains '403 accessDenied' } }
        @{ Type = 'intune/role-definition-windows365'; Check = { param($e) @($e.source.notLicensedErrors) -contains '403 accessDenied' } }
        @{ Type = 'intune/user-settings-policy-windows365'; Check = { param($e) @($e.source.notLicensedErrors) -contains '403 accessDenied' } }
        # The list leaves out each workflow's tasks and executionConditions: each workflow is read again by id.
        @{ Type = 'entra/identity-governance-lifecycle-workflow'; Check = { param($e) $e.source.readEach -eq $true -and -not $e.source.keys } }
        # These lists leave out the content, or return it empty, with no error: each object is read again by id.
        @{ Type = 'intune/device-health-script'; Check = { param($e) $e.source.readEach -eq $true } }
        @{ Type = 'intune/device-configuration-platform-script-windows'; Check = { param($e) $e.source.readEach -eq $true } }
        @{ Type = 'intune/device-configuration-platform-script-macos'; Check = { param($e) $e.source.readEach -eq $true } }
        @{ Type = 'intune/device-compliance-script'; Check = { param($e) $e.source.readEach -eq $true } }
        @{ Type = 'intune/hardware-configuration'; Check = { param($e) $e.source.readEach -eq $true } }
        @{ Type = 'intune/multi-admin-approval-policy'; Check = { param($e) $e.source.readEach -eq $true } }
        # Relationships that are configuration and that Graph never returns with the object.
        @{ Type = 'intune/app-protection-policy-ios'; Check = { param($e) @($e.children.property) -contains 'apps' } }
        @{ Type = 'intune/app-protection-policy-android'; Check = { param($e) @($e.children.property) -contains 'apps' } }
        @{ Type = 'intune/app-protection-policy-windows10'; Check = { param($e) @($e.children.property) -contains 'apps' } }
        @{ Type = 'intune/app-configuration-policy'; Check = { param($e) @($e.children.property) -contains 'apps' } }
        @{ Type = 'entra/feature-rollout-policy'; Check = { param($e) @($e.children.property) -contains 'appliesTo' } }
        @{ Type = 'global-secure-access/cloud-firewall-policy'; Check = { param($e) @($e.children.property) -contains 'policyRules' } }
        @{ Type = 'global-secure-access/threat-intelligence-policy'; Check = { param($e) @($e.children.property) -contains 'policyRules' } }
        # Graph sets lastModifiedDateTime of a message to the time of the read, so it is left out.
        @{ Type = 'intune/device-compliance-notification-message-template'; Check = { param($e) $c = @($e.children | Where-Object property -EQ 'localizedNotificationMessages'); $c.Count -eq 1 -and $c[0].select -contains 'messageTemplate' -and $c[0].select -notcontains 'lastModifiedDateTime' } }
        # No list operation: each supported setting is read by its id; delegated permission only.
        @{ Type = 'copilot/policy-setting'; Check = { param($e) @($e.source.keys).Count -ge 5 -and @($e.source.keys) -contains 'microsoft.copilot.allowwebsearch' -and $null -eq $e.restore.create } }
    ) {
        $entry = ($script:Entries | Where-Object { $_.Entry.type -eq $Type }).Entry
        $entry | Should -Not -BeNullOrEmpty
        & $Check $entry | Should -BeTrue
    }
}

Describe 'Maester Backup catalogue: properties Graph changes on every read' {
    BeforeAll {
        $repoRoot = (Resolve-Path "$PSScriptRoot/../../..").Path
        if (-not ('Maester.Engine.Backup.MtBackupJson' -as [type])) {
            Add-Type -LiteralPath (Join-Path $repoRoot 'powershell/lib/Maester.Engine.dll')
        }
        $file = Join-Path $repoRoot 'powershell/assets/backup/catalogue/intune/apple-mdm-push-notification-certificate.json'
        $script:ApnsEntry = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    }

    It 'gives the Apple MDM push certificate the same content hash when Graph returns a new id for the same certificate' {
        # GET /deviceManagement/applePushNotificationCertificate answers with a new random id on each read
        # (seen three reads in a row on a demo tenant), so a backup followed by a drift check showed a false change.
        $read1 = '{"id":"fa4efa4e-0000-0000-0000-000000000001","appleIdentifier":"admin@contoso.example","topicIdentifier":"com.apple.mgmt.External.fa4efa4e","expirationDateTime":"2027-06-01T00:00:00Z","certificateSerialNumber":"0A1B2C"}'
        $read2 = '{"id":"fa4efa4e-0000-0000-0000-000000000002","appleIdentifier":"admin@contoso.example","topicIdentifier":"com.apple.mgmt.External.fa4efa4e","expirationDateTime":"2027-06-01T00:00:00Z","certificateSerialNumber":"0A1B2C"}'
        $volatile = [string[]]@($script:ApnsEntry.volatile)
        $script:ApnsEntry.source.singleton | Should -BeTrue -Because 'a singleton is stored with an empty key, so the id is not part of its identity'
        [Maester.Engine.Backup.MtBackupJson]::ContentHash($read1, $volatile) | Should -Be ([Maester.Engine.Backup.MtBackupJson]::ContentHash($read2, $volatile))
    }
}
