# New-MtRestorePlan, Invoke-MtRestore and Get-MtRestore against a real store, with Graph emulated by a mock of the transport.
BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force
    $script:Tenant = 'fa4efa4e-0000-4000-8000-000000000000'
    $script:CaKey = 'fa4efa4e-0000-4000-8000-00000000c001'
    $script:NlKey = 'fa4efa4e-0000-4000-8000-00000000b001'
    $script:GroupKey = 'fa4efa4e-0000-4000-8000-00000000d001'

    function Write-TestSnapshot {
        param([string] $Root, [object[]] $Objects)
        $store = [Maester.Engine.Backup.MtBackupStore]::Open($Root)
        $id = "20261201T010000Z_$($script:Tenant)"
        $types = foreach ($group in ($Objects | Group-Object Type)) {
            $refs = foreach ($o in $group.Group) {
                $store.WriteObject($o.Type, 'beta', '/x', $o.Key, $o.Name, ($o.Object | ConvertTo-Json -Depth 10 -Compress), [string[]]@('modifiedDateTime'))
            }
            [ordered]@{ type = $group.Name; status = 'complete'; count = @($refs).Count
                objects = @($refs | ForEach-Object { [ordered]@{ key = $_.Key; name = $_.Name; sha256 = $_.Sha256; contentHash = $_.ContentHash } }) }
        }
        $null = $store.WriteManifest(([ordered]@{ formatVersion = '1.0.0'; snapshotId = $id; tenantId = $script:Tenant; startedAt = '2026-12-01T01:00:00Z'
                    completedAt = '2026-12-01T01:01:00Z'; maesterVersion = '3.1.0'; status = 'partial'; types = @($types); gaps = @() } | ConvertTo-Json -Depth 10))
        $id
    }

    function Get-CaPolicy([string] $State) {
        [ordered]@{ id = $script:CaKey; displayName = 'MaesterRestoreEval Block'; state = $State; modifiedDateTime = '2026-11-01T00:00:00Z'
            conditions = @{ users = @{ includeUsers = @('All') }; locations = @{ includeLocations = @('All'); excludeLocations = @($script:NlKey) }; clientAppTypes = @('all') }
            grantControls = @{ operator = 'OR'; builtInControls = @('block') } }
    }

    function Get-NamedLocation {
        [ordered]@{ '@odata.type' = '#microsoft.graph.ipNamedLocation'; id = $script:NlKey; displayName = 'MaesterRestoreEval Office'; isTrusted = $true
            ipRanges = @(@{ '@odata.type' = '#microsoft.graph.iPv4CidrRange'; cidrAddress = '203.0.113.0/24' }) }
    }

    # The emulated tenant: path (without the API version) to JSON.
    function Set-LiveObject([string] $Path, $Object) { $script:Live[$Path] = ($Object | ConvertTo-Json -Depth 10 -Compress) }

    function Get-NotFound([string] $Uri) {
        "Request failed with status 404 (NotFound): {`"error`":{`"code`":`"Request_ResourceNotFound`",`"message`":`"$Uri was not found.`"}}"
    }
}

Describe 'Maester Backup restore commands' {
    BeforeEach {
        $script:Root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))
        $script:Live = @{}
        $script:Sent = [System.Collections.Generic.List[string]]::new()
        $script:Next = 0
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = $script:Tenant; AuthType = 'Delegated'; Account = 'admin@contoso.example' } }
        Mock -ModuleName Maester Invoke-MtGraphTransport {
            $text = $Uri.OriginalString
            $path = '/' + (($text -replace '^(beta|v1\.0)/', '') -replace '\?.*$', '')
            if ($Method -eq 'GET') {
                if ($script:Live.ContainsKey($path)) { return $script:Live[$path] }
                if ($path -match '^/groups/([^/]+)/(members|owners)$') { return '{"value":[]}' }
                if ($path -match '/namedLocations$' -or $path -match '/policies$') { return '{"value":[]}' }
                throw (Get-NotFound $path)
            }
            $script:Sent.Add("$Method $path")
            if ($Method -eq 'PATCH') {
                $o = $script:Live[$path] | ConvertFrom-Json -AsHashtable
                $patch = $Body | ConvertFrom-Json -AsHashtable
                foreach ($k in $patch.Keys) { $o[$k] = $patch[$k] }
                $script:Live[$path] = $o | ConvertTo-Json -Depth 10 -Compress
                return $null
            }
            if ($Method -eq 'POST') {
                $script:Next++
                $o = $Body | ConvertFrom-Json -AsHashtable
                $o.id = 'fa4efa4e-0000-4000-8000-' + $script:Next.ToString('000000000000')
                $script:Live["$path/$($o.id)"] = $o | ConvertTo-Json -Depth 10 -Compress
                return $script:Live["$path/$($o.id)"]
            }
            throw "Not emulated: $Method $path"
        }
    }

    It 'plans an update without writing, and runs it after the plan is reviewed' {
        $snap = Write-TestSnapshot -Root $script:Root -Objects @(
            @{ Type = 'entra/conditional-access-policy'; Key = $script:CaKey; Name = 'MaesterRestoreEval Block'; Object = (Get-CaPolicy -State 'disabled') }
            @{ Type = 'entra/named-location-policy'; Key = $script:NlKey; Name = 'MaesterRestoreEval Office'; Object = (Get-NamedLocation) })
        Set-LiveObject "/identity/conditionalAccess/policies/$($script:CaKey)" (Get-CaPolicy -State 'enabled')
        Set-LiveObject "/identity/conditionalAccess/namedLocations/$($script:NlKey)" (Get-NamedLocation)

        $steps = @(New-MtRestorePlan -Path $script:Root -Type 'entra/conditional-access-policy' -Key $script:CaKey -InformationAction SilentlyContinue)
        $steps.Count | Should -Be 1
        $steps[0].Action | Should -Be 'update'
        $steps[0].Properties | Should -Be @('state')
        $steps[0].Requests[0].Body | Should -Be '{"state":"disabled"}'
        $script:Sent | Should -BeNullOrEmpty -Because 'planning only reads'
        Test-Path (Join-Path -Path $script:Root -ChildPath "restores/$($steps[0].PlanId)/plan.json") | Should -BeTrue

        $result = @($steps | Invoke-MtRestore -Path $script:Root -Confirm:$false -VerifySeconds 0 -InformationAction SilentlyContinue)
        $result[0].Status | Should -Be 'verified'
        $script:Sent | Should -Be @("PATCH /identity/conditionalAccess/policies/$($script:CaKey)")
        ($script:Live["/identity/conditionalAccess/policies/$($script:CaKey)"] | ConvertFrom-Json).state | Should -Be 'disabled'

        $plans = @(Get-MtRestore -Path $script:Root)
        $plans[0].Status | Should -Be 'Done'
        (Get-MtRestore -Path $script:Root -PlanId $steps[0].PlanId)[0].Status | Should -Be 'verified'
    }

    It 'recreates a deleted policy and its named location with -IncludeDependencies' {
        $snap = Write-TestSnapshot -Root $script:Root -Objects @(
            @{ Type = 'entra/conditional-access-policy'; Key = $script:CaKey; Name = 'MaesterRestoreEval Block'; Object = (Get-CaPolicy -State 'disabled') }
            @{ Type = 'entra/named-location-policy'; Key = $script:NlKey; Name = 'MaesterRestoreEval Office'; Object = (Get-NamedLocation) })

        $blocked = @(New-MtRestorePlan -Path $script:Root -Type 'entra/conditional-access-policy' -Key $script:CaKey -InformationAction SilentlyContinue)
        $blocked.Action | Should -Be @('blocked', 'blocked')

        $steps = @(New-MtRestorePlan -Path $script:Root -Type 'entra/conditional-access-policy' -Key $script:CaKey -IncludeDependencies -InformationAction SilentlyContinue)
        $steps.Action | Should -Be @('create', 'create')
        $result = @(Invoke-MtRestore -Path $script:Root -PlanId $steps[0].PlanId -Confirm:$false -VerifySeconds 0 -InformationAction SilentlyContinue)
        $result.Status | Should -Be @('verified', 'verified')
        $script:Sent | Should -Be @('POST /identity/conditionalAccess/namedLocations', 'POST /identity/conditionalAccess/policies')
        $policy = $script:Live["/identity/conditionalAccess/policies/$($result[1].LiveKey)"] | ConvertFrom-Json
        $policy.conditions.locations.excludeLocations | Should -Be @($result[0].LiveKey)
    }

    It 'stops at a failed step and says how to get help' {
        $snap = Write-TestSnapshot -Root $script:Root -Objects @(
            @{ Type = 'entra/named-location-policy'; Key = $script:NlKey; Name = 'MaesterRestoreEval Office'; Object = (Get-NamedLocation) })
        $steps = @(New-MtRestorePlan -Path $script:Root -Type 'entra/named-location-policy' -Key $script:NlKey -InformationAction SilentlyContinue)
        Mock -ModuleName Maester Invoke-MtGraphTransport -ParameterFilter { $Method -eq 'POST' } {
            throw 'Request failed with status 400 (BadRequest): x-ms-ags-diagnostic: {"ServerInfo":{"DataCenter":"Central US"}} {"error":{"code":"BadRequest","message":"Emulated failure for owner@contoso.example."}}'
        }
        $warnings = $null
        $result = @(Invoke-MtRestore -Path $script:Root -PlanId $steps[0].PlanId -Confirm:$false -VerifySeconds 0 -WarningVariable warnings -WarningAction SilentlyContinue)
        $result[0].Status | Should -Be 'failed'
        $result[0].Message | Should -Match 'Emulated failure'
        "$warnings" | Should -Match "Export-MtRestoreDiagnostic -PlanId $($steps[0].PlanId)"
        $row = Get-MtRestore -Path $script:Root -PlanId $steps[0].PlanId
        $row.HttpStatus | Should -Be 400

        $zip = Export-MtRestoreDiagnostic -Path $script:Root -PlanId $steps[0].PlanId -OutputPath (Join-Path -Path $TestDrive -ChildPath 'diag.zip') -InformationAction SilentlyContinue
        $out = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))
        Expand-Archive -Path $zip.FullName -DestinationPath $out
        @(Get-ChildItem $out -Recurse -File | ForEach-Object { $_.FullName.Substring($out.Length + 1) -replace '\\', '/' } | Sort-Object) |
            Should -Be @('catalogue/entra_named-location-policy.json', 'environment.json', 'journal.ndjson', 'objects/s1.json', 'plan.json', 'PROMPT.md', 'recipes/entra_named-location-policy.json')
        $prompt = Get-Content (Join-Path -Path $out -ChildPath 'PROMPT.md') -Raw
        $prompt | Should -Match 'Step s1 \(create entra/named-location-policy'
        $prompt | Should -Match 'HTTP 400'
        foreach ($file in Get-ChildItem $out -Recurse -File) {
            Get-Content $file.FullName -Raw | Should -Not -Match 'owner@contoso\.example' -Because 'email addresses are replaced'
        }
    }

    It 'asks for confirmation before writing' {
        $snap = Write-TestSnapshot -Root $script:Root -Objects @(
            @{ Type = 'entra/named-location-policy'; Key = $script:NlKey; Name = 'MaesterRestoreEval Office'; Object = (Get-NamedLocation) })
        $steps = @(New-MtRestorePlan -Path $script:Root -Type 'entra/named-location-policy' -Key $script:NlKey -InformationAction SilentlyContinue)
        $null = Invoke-MtRestore -Path $script:Root -PlanId $steps[0].PlanId -WhatIf
        $script:Sent | Should -BeNullOrEmpty
    }

    It 'refuses a snapshot of another tenant' {
        $snap = Write-TestSnapshot -Root $script:Root -Objects @(
            @{ Type = 'entra/named-location-policy'; Key = $script:NlKey; Name = 'MaesterRestoreEval Office'; Object = (Get-NamedLocation) })
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-0000000000ff'; AuthType = 'Delegated' } }
        { New-MtRestorePlan -Path $script:Root -Type 'entra/named-location-policy' -Key $script:NlKey -SnapshotId $snap } | Should -Throw '*not of the connected tenant*'
    }
}

Describe 'Restore recipes' {
    It 'name a catalogue type, with the API version the backup reads it with' {
        $recipes = InModuleScope Maester { Get-MtRestoreRecipe }
        foreach ($recipe in $recipes.Values) {
            $entry = Get-MtBackupCatalogue -Type $recipe.Type
            $entry | Should -Not -BeNullOrEmpty -Because "$($recipe.Type) needs a catalogue entry"
            if ($recipe.IsCmdlet) {
                # A cmdlet recipe reads with the catalogue's own cmdlet, on the same endpoint.
                $entry.source.kind | Should -Be 'cmdlet' -Because "$($recipe.Type) is a cmdlet recipe"
                $entry.source.endpoint | Should -Be $recipe.Endpoint -Because "$($recipe.Type) is compared with what the backup read"
                $entry.source.command | Should -Be $recipe.Commands.Get -Because "$($recipe.Type) reads back with the backup's cmdlet"
            } else {
                $entry.source.apiVersion | Should -Be $recipe.ApiVersion -Because "$($recipe.Type) is compared with what the backup read"
            }
            [bool]$entry.source.singleton | Should -Be $recipe.Singleton
        }
    }
}

Describe 'Get-MtGraphScope -Restore' {
    It 'adds the write permissions of the restore recipes only when asked' {
        $default = Get-MtGraphScope
        $restore = Get-MtGraphScope -Restore
        $default | Should -Not -Contain 'Policy.ReadWrite.ConditionalAccess'
        $restore | Should -Contain 'Policy.ReadWrite.ConditionalAccess'
        $restore | Should -Contain 'Group.ReadWrite.All'
        (Get-MtGraphScope -Backup) | Where-Object { $_ -match 'ReadWrite' } | Should -BeNullOrEmpty
    }
}
