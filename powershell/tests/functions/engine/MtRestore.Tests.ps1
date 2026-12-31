BeforeAll {
    # Load only the engine DLL, as the other engine tests do, so these run without Maester's dependencies.
    Import-Module "$PSScriptRoot/../../../lib/Maester.Engine.dll" -Force

    $script:tenant = 'fa4efa4e-0000-4000-8000-000000000000'
    $script:recipes = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::LoadFolder("$PSScriptRoot/../../../assets/backup/restore")
    $script:ca = 'entra/conditional-access-policy'
    $script:nl = 'entra/named-location-policy'
    $script:group = 'entra/group'
    $script:authz = 'entra/authorization-policy'

    $script:volatileOf = @{
        $script:ca    = @('modifiedDateTime')
        $script:nl    = @('modifiedDateTime')
        $script:group = @('renewedDateTime')
        $script:authz = @()
    }

    function New-TestStore {
        [Maester.Engine.Backup.MtBackupStore]::Open((Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))))
    }

    # Writes a snapshot holding the objects: @{ Type; Key; Name; Object (hashtable) }.
    function Write-TestSnapshot {
        param($Store, [object[]] $Objects, [string] $Time = '20261201T010000Z', [string] $Status = 'complete')
        $id = "$($Time)_$($script:tenant)"
        $types = foreach ($group in ($Objects | Group-Object Type)) {
            $refs = foreach ($o in $group.Group) {
                $json = $o.Object | ConvertTo-Json -Depth 10 -Compress
                $Store.WriteObject($o.Type, 'beta', '/x', $o.Key, $o.Name, $json, [string[]]$script:volatileOf[$o.Type])
            }
            [ordered]@{
                type = $group.Name; status = $Status; count = @($refs).Count
                objects = @($refs | ForEach-Object { [ordered]@{ key = $_.Key; name = $_.Name; sha256 = $_.Sha256; contentHash = $_.ContentHash } })
            }
        }
        $manifest = [ordered]@{
            formatVersion = '1.0.0'; snapshotId = $id; tenantId = $script:tenant
            startedAt = '2026-12-01T01:00:00Z'; completedAt = '2026-12-01T01:01:00Z'; maesterVersion = '3.1.0'; status = 'partial'
            types = @($types); gaps = @()
        }
        $null = $Store.WriteManifest(($manifest | ConvertTo-Json -Depth 10))
        $id
    }

    # An emulated tenant: live and soft-deleted objects by "type|key", and the requests it was sent.
    function New-FakeTenant {
        $t = [pscustomobject]@{ Live = @{}; Deleted = @{}; Sent = [System.Collections.Generic.List[string]]::new(); Next = 0; Fail = @{} }
        $t
    }

    function Set-Live($Tenant, [string] $Type, [string] $Key, [hashtable] $Object) {
        $Tenant.Live["$Type|$Key"] = ($Object | ConvertTo-Json -Depth 10 -Compress)
    }

    function Get-Live($Tenant, [string] $Type, [string] $Key) {
        $json = $Tenant.Live["$Type|$Key"]
        if ($json) { $json | ConvertFrom-Json -AsHashtable }
    }

    function New-LiveSource($Tenant) {
        $src = [Maester.Engine.Backup.Restore.MtRestoreLiveSource]::new()
        $src.GetLive = [Func[string, string, string]] { param($type, $key) $Tenant.Live["$type|$key"] }.GetNewClosure()
        $src.GetDeleted = [Func[string, string, string]] { param($type, $key) $Tenant.Deleted["$type|$key"] }.GetNewClosure()
        $src
    }

    # The emulated tenant's answer to one request.
    function New-Sender($Tenant) {
        # A closure sees only its own variables, so the type names and the path mapping are captured here.
        $ca = $script:ca; $nl = $script:nl; $group = $script:group; $authz = $script:authz
        $typeFor = {
            param([string] $Path)
            switch -Regex ($Path) {
                '^/identity/conditionalAccess/(deletedItems/)?policies' { return $ca }
                '^/identity/conditionalAccess/(deletedItems/)?namedLocations' { return $nl }
                '^/policies/authorizationPolicy' { return $authz }
                '^/(groups|directory/deletedItems)' { return $group }
            }
        }.GetNewClosure()
        [Func[string, string, string, Maester.Engine.Backup.Restore.MtRestoreResponse]] {
            param($method, $path, $body)
            $Tenant.Sent.Add("$method $path")
            $r = [Maester.Engine.Backup.Restore.MtRestoreResponse]::new()
            foreach ($pattern in @($Tenant.Fail.Keys)) {
                if ("$method $path" -like $pattern) { $r.Status = $Tenant.Fail[$pattern]; $r.Body = '{"error":{"code":"Request_BadRequest","message":"Emulated failure."}}'; return $r }
            }
            $type = & $typeFor $path
            $segments = $path.Trim('/').Split('/')
            if ($method -eq 'POST' -and $path.EndsWith('/restore')) {
                $key = [uri]::UnescapeDataString($segments[-2])
                $Tenant.Live["$type|$key"] = $Tenant.Deleted["$type|$key"]; $Tenant.Deleted.Remove("$type|$key")
                $r.Status = 200; $r.Body = $Tenant.Live["$type|$key"]; return $r
            }
            if ($method -eq 'DELETE' -and $path.EndsWith('/$ref') -and $segments.Count -ge 5) {
                $key = [uri]::UnescapeDataString($segments[1]); $prop = $segments[2]; $ref = [uri]::UnescapeDataString($segments[3])
                $o = $Tenant.Live["$type|$key"] | ConvertFrom-Json -AsHashtable
                $o[$prop] = @(@($o[$prop]) | Where-Object { $_ -and $_ -ne $ref })
                $Tenant.Live["$type|$key"] = $o | ConvertTo-Json -Depth 10 -Compress
                $r.Status = 204; return $r
            }
            if ($method -eq 'POST' -and $path.EndsWith('/$ref')) {
                $key = [uri]::UnescapeDataString($segments[1]); $prop = $segments[2]
                $ref = ($body | ConvertFrom-Json).'@odata.id'.Split('/')[-1]
                if ($ref -like '*dead*') { $r.Status = 404; $r.Body = '{"error":{"code":"Request_ResourceNotFound","message":"Resource does not exist."}}'; return $r }
                $o = $Tenant.Live["$type|$key"] | ConvertFrom-Json -AsHashtable
                $o[$prop] = @(@($o[$prop]) + $ref | Where-Object { $_ } | Sort-Object -Unique)
                $Tenant.Live["$type|$key"] = $o | ConvertTo-Json -Depth 10 -Compress
                $r.Status = 204; return $r
            }
            if ($method -eq 'POST') {
                $Tenant.Next++
                $o = $body | ConvertFrom-Json -AsHashtable
                $o.id = 'fa4efa4e-0000-4000-8000-' + $Tenant.Next.ToString('000000000000')
                if ($type -eq $group) { $o.members = @(); $o.owners = @() }
                $Tenant.Live["$type|$($o.id)"] = $o | ConvertTo-Json -Depth 10 -Compress
                $r.Status = 201; $r.Body = $Tenant.Live["$type|$($o.id)"]; return $r
            }
            if ($method -eq 'PATCH') {
                $key = if ($type -eq $authz) { '' } else { [uri]::UnescapeDataString($segments[-1]) }
                $o = $Tenant.Live["$type|$key"] | ConvertFrom-Json -AsHashtable
                $patch = $body | ConvertFrom-Json -AsHashtable
                foreach ($k in $patch.Keys) { $o[$k] = $patch[$k] }
                $Tenant.Live["$type|$key"] = $o | ConvertTo-Json -Depth 10 -Compress
                $r.Status = 204; return $r
            }
            $r.Status = 400; $r.Body = '{"error":{"message":"Not emulated."}}'; $r
        }.GetNewClosure()
    }

    function New-Planner($Store, $SnapshotId, $Tenant, [switch] $IncludeDependencies, [switch] $AppOnly) {
        $p = [Maester.Engine.Backup.Restore.MtRestorePlanner]::new($Store, $SnapshotId, $script:recipes, (New-LiveSource -Tenant $Tenant))
        $p.IncludeDependencies = $IncludeDependencies.IsPresent
        $p.AppOnly = $AppOnly.IsPresent
        foreach ($pair in [Maester.Engine.Backup.Restore.MtRestoreJournal]::ReadLineage($Store, $script:tenant).GetEnumerator()) { $p.Lineage[$pair.Key] = $pair.Value }
        $p
    }

    function Invoke-TestRun($Store, $Plan, $Tenant, [string[]] $StepIds) {
        $getLive = [Func[string, string, string]] { param($type, $key) $Tenant.Live["$type|$key"] }.GetNewClosure()
        $runner = [Maester.Engine.Backup.Restore.MtRestoreRunner]::new($Store, $Plan, $script:recipes, (New-Sender -Tenant $Tenant), $getLive)
        $runner.Sleep = [Action[int]] { param($ms) }
        $runner.VerifySeconds = 0
        if ($StepIds) { $runner.StepIds = $StepIds }
        $runner.Run()
    }

    function New-Target([string] $Type, [string] $Key) { [Maester.Engine.Backup.Restore.MtRestoreTarget]::new($Type, $Key) }

    $script:nlKey = 'fa4efa4e-0000-4000-8000-00000000b001'
    $script:caKey = 'fa4efa4e-0000-4000-8000-00000000c001'
    $script:groupKey = 'fa4efa4e-0000-4000-8000-00000000d001'

    function Get-NamedLocation {
        @{ '@odata.type' = '#microsoft.graph.ipNamedLocation'; id = $script:nlKey; displayName = 'Office'; isTrusted = $true
            ipRanges = @(@{ '@odata.type' = '#microsoft.graph.iPv4CidrRange'; cidrAddress = '203.0.113.0/24' }); modifiedDateTime = '2026-11-01T00:00:00Z' }
    }

    function Get-CaPolicy([string] $State = 'disabled') {
        @{ id = $script:caKey; displayName = 'MaesterRestoreEval Block outside office'; state = $State; modifiedDateTime = '2026-11-01T00:00:00Z'
            conditions = @{ users = @{ includeUsers = @('All'); excludeGroups = @($script:groupKey) }
                locations = @{ includeLocations = @('All'); excludeLocations = @($script:nlKey) }; clientAppTypes = @('all') }
            grantControls = @{ operator = 'OR'; builtInControls = @('block') } }
    }

    function Get-TestGroup([string[]] $Members = @('fa4efa4e-0000-4000-8000-00000000e001', 'fa4efa4e-0000-4000-8000-00000000e002')) {
        @{ id = $script:groupKey; displayName = 'MaesterRestoreEval Break glass'; mailNickname = 'mreval-bg'; mailEnabled = $false; securityEnabled = $true
            groupTypes = @(); renewedDateTime = '2026-11-01T00:00:00Z'; members = $Members; owners = @() }
    }

    function New-StandardSnapshot($Store) {
        Write-TestSnapshot -Store $Store -Objects @(
            @{ Type = $script:nl; Key = $script:nlKey; Name = 'Office'; Object = (Get-NamedLocation) }
            @{ Type = $script:ca; Key = $script:caKey; Name = 'MaesterRestoreEval Block outside office'; Object = (Get-CaPolicy) }
            @{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = (Get-TestGroup) }
        )
    }
}

Describe 'MtRestoreRecipe' {
    It 'loads the shipped recipes' {
        foreach ($type in @($script:authz, $script:ca, $script:group, $script:nl)) { $script:recipes.Keys | Should -Contain $type }
        # Tested app-only on a live tenant: a Conditional Access policy comes back from the recycle bin.
        $script:recipes[$script:ca].Undelete.DelegatedOnly | Should -BeFalse
        $script:recipes[$script:authz].Singleton | Should -BeTrue
    }

    It 'rejects a recipe without the fields a restore needs' {
        { [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse('{"type":"entra/x","operations":["update"]}') } | Should -Throw
        { [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse('{"type":"entra/x","apiVersion":"beta","listPath":"/x","itemPath":"/x/{id}","operations":["teleport"],"permissions":["X"]}') } | Should -Throw
    }

    It 'credits the author of every shipped recipe, and only by GitHub login' {
        # maester.dev's contributors page and restore coverage page, and New-MtRestorePlan, name these people.
        foreach ($recipe in $script:recipes.Values) {
            $recipe.Credits | Should -Not -BeNullOrEmpty -Because "$($recipe.Type) ships with Maester, so its recipe.json names its author in credits.author"
            $recipe.Credits.Author | Should -Not -BeNullOrEmpty -Because "$($recipe.Type) needs credits.author"
        }
    }

    It 'reads the credits of a recipe, and rejects credits that are not GitHub logins or have no test date' {
        $base = '{"type":"entra/x","apiVersion":"beta","listPath":"/x","itemPath":"/x/{id}","operations":["update"],"permissions":["X"],"credits":'
        $recipe = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse($base + '{"author":"octocat","contributors":["hubot"],"testedBy":[{"github":"mona-lisa","date":"2027-01-12","maester":"3.1.0","auth":"AppOnly","evals":["L1","L3"]}],"fixedBy":[{"github":"hubot","issue":12}],"reportedBy":[{"github":"octocat","issue":12}]}}')
        $recipe.Credits.Author | Should -Be 'octocat'
        $recipe.Credits.TestedBy[0].Github | Should -Be 'mona-lisa'
        $recipe.Credits.TestedBy[0].Evals | Should -Be @('L1', 'L3')
        $recipe.Credits.FixedBy[0].Issue | Should -Be 12
        # A recipe of your own needs no credits.
        [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse('{"type":"entra/x","apiVersion":"beta","listPath":"/x","itemPath":"/x/{id}","operations":["update"],"permissions":["X"]}').Credits | Should -BeNullOrEmpty
        { [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse($base + '{}}') } | Should -Throw '*credits.author*'
        { [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse($base + '{"author":"<script>"}}') } | Should -Throw '*credits.author*'
        { [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse($base + '{"author":"octocat","contributors":["-bad"]}}') } | Should -Throw '*not a GitHub login*'
        { [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse($base + '{"author":"octocat","testedBy":[{"github":"hubot"}]}}') } | Should -Throw '*needs date*'
        { [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse($base + '{"author":"octocat","testedBy":[{"github":"hubot","date":"12/01/2027"}]}}') } | Should -Throw '*needs date*'
        { [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse($base + '{"author":"octocat","fixedBy":[{"issue":3}]}}') } | Should -Throw '*fixedBy*'
    }
}

Describe 'MtRestorePlanner and MtRestoreRunner' {
    It 'plans no change when the tenant matches the backup' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:ca -Key $script:caKey -Object (Get-CaPolicy)
        Set-Live -Tenant $t -Type $script:nl -Key $script:nlKey -Object (Get-NamedLocation)
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)
        $live = Get-Live -Tenant $t -Type $script:ca -Key $script:caKey; $live.modifiedDateTime = '2026-12-20T00:00:00Z'; Set-Live -Tenant $t -Type $script:ca -Key $script:caKey -Object $live

        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        $plan.Steps.Count | Should -Be 1
        $plan.Steps[0].Action | Should -Be 'noChange'
        $plan.Permissions | Should -BeNullOrEmpty
    }

    It 'updates only the properties that differ, and verifies them' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:ca -Key $script:caKey -Object (Get-CaPolicy -State 'enabled')
        Set-Live -Tenant $t -Type $script:nl -Key $script:nlKey -Object (Get-NamedLocation)
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)

        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        $step = $plan.Steps | Where-Object Action -EQ 'update'
        $step.Properties | Should -Be @('state')
        $step.Requests[0].Method | Should -Be 'PATCH'
        $step.Requests[0].Path | Should -Be "/identity/conditionalAccess/policies/$($script:caKey)"
        $step.Requests[0].Body | Should -Be '{"state":"disabled"}'
        $plan.Permissions | Should -Contain 'Policy.ReadWrite.ConditionalAccess'

        $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        $result.Status | Should -Be 'succeeded'
        ($result.Steps | Where-Object StepId -EQ $step.Id).Status | Should -Be 'verified'
        (Get-Live -Tenant $t -Type $script:ca -Key $script:caKey).state | Should -Be 'disabled'
    }

    It 'compares unordered arrays as sets' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        $nl = Get-NamedLocation; $nl.ipRanges = @(@{ '@odata.type' = '#microsoft.graph.iPv4CidrRange'; cidrAddress = '203.0.113.0/24' })
        Set-Live -Tenant $t -Type $script:nl -Key $script:nlKey -Object $nl
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:nl -Key $script:nlKey))
        $plan.Steps[0].Action | Should -Be 'noChange'
    }

    It 'blocks a deleted dependency unless -IncludeDependencies is set, and names -Map' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)

        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        $nlStep = $plan.Steps | Where-Object Type -EQ $script:nl
        $nlStep.Action | Should -Be 'blocked'
        $nlStep.Reason | Should -Match '-IncludeDependencies'
        $nlStep.Reason | Should -Match '-Map'
        ($plan.Steps | Where-Object Type -EQ $script:ca).Action | Should -Be 'blocked'
    }

    It 'recreates a policy and the named location it needs, in order, and points the policy at the new location' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)

        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t -IncludeDependencies).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        $plan.Steps.Action | Should -Be @('create', 'create')
        $plan.Steps[0].Type | Should -Be $script:nl
        $plan.Steps[1].Needs | Should -Be @('s1')
        $plan.Edges | Where-Object { $_.From -eq 's2' -and $_.To -eq 's1' } | Should -Not -BeNullOrEmpty
        $plan.Steps[1].Requests[0].Body | Should -Not -Match '"id"'

        $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        $result.Status | Should -Be 'succeeded'
        $newNl = $result.Steps[0].LiveKey
        $newCa = $result.Steps[1].LiveKey
        $newNl | Should -Not -Be $script:nlKey
        (Get-Live -Tenant $t -Type $script:ca -Key $newCa).conditions.locations.excludeLocations | Should -Be @($newNl)
        (Get-Live -Tenant $t -Type $script:ca -Key $newCa).state | Should -Be 'disabled'

        $lineage = [Maester.Engine.Backup.Restore.MtRestoreJournal]::ReadLineage($store, $script:tenant)
        $lineage["$($script:nl)|$($script:nlKey)"] | Should -Be $newNl
        $lineage["$($script:ca)|$($script:caKey)"] | Should -Be $newCa

        # Planning again follows the lineage, so nothing is created twice.
        $again = (New-Planner -Store $store -SnapshotId $snap -Tenant $t -IncludeDependencies).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        $again.Steps.Action | Should -Be @('noChange')
        $again.Steps[0].Reason | Should -Match 'Restored earlier'
    }

    It 'prefers the recycle bin, which keeps the id, for a signed-in admin' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)
        Set-Live -Tenant $t -Type $script:nl -Key $script:nlKey -Object (Get-NamedLocation)
        $t.Deleted["$($script:ca)|$($script:caKey)"] = ((Get-CaPolicy -State 'enabled') | ConvertTo-Json -Depth 10 -Compress)

        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        $plan.Steps.Action | Should -Be @('undelete', 'update')
        $plan.Steps[0].Requests[0].Path | Should -Be "/identity/conditionalAccess/deletedItems/policies/$($script:caKey)/restore"
        $plan.Steps[1].Needs | Should -Be @('s1')

        $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        $result.Status | Should -Be 'succeeded'
        (Get-Live -Tenant $t -Type $script:ca -Key $script:caKey).state | Should -Be 'disabled'
    }

    It 'recreates instead of undeleting when signed in app-only and the undelete needs an admin' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)
        Set-Live -Tenant $t -Type $script:nl -Key $script:nlKey -Object (Get-NamedLocation)
        $t.Deleted["$($script:ca)|$($script:caKey)"] = ((Get-CaPolicy) | ConvertTo-Json -Depth 10 -Compress)

        # The shipped Conditional Access recipe undeletes app-only; a recipe that marks the undelete delegated-only recreates.
        (New-Planner -Store $store -SnapshotId $snap -Tenant $t -AppOnly).Plan(@(New-Target -Type $script:ca -Key $script:caKey)).Steps[0].Action |
            Should -Be 'undelete'
        $script:recipes[$script:ca].Undelete.DelegatedOnly = $true
        try {
            $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t -AppOnly).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        } finally {
            $script:recipes[$script:ca].Undelete.DelegatedOnly = $false
        }
        $plan.Steps[0].Action | Should -Be 'create'
        ($plan.Steps[0].Warnings -join ' ') | Should -Match 'signed-in admin'
    }

    It 'stops when the object changed after the plan was made, and names Export-MtRestoreDiagnostic' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:ca -Key $script:caKey -Object (Get-CaPolicy -State 'enabled')
        Set-Live -Tenant $t -Type $script:nl -Key $script:nlKey -Object (Get-NamedLocation)
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:ca -Key $script:caKey))

        $live = Get-Live -Tenant $t -Type $script:ca -Key $script:caKey; $live.displayName = 'Renamed by someone'; Set-Live -Tenant $t -Type $script:ca -Key $script:caKey -Object $live
        $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        $result.Status | Should -Be 'failed'
        $result.Steps[0].Message | Should -Match 'changed in the tenant after the plan'
        $result.Message | Should -Match "Export-MtRestoreDiagnostic -PlanId $($plan.PlanId)"
        $t.Sent | Should -BeNullOrEmpty
    }

    It 'resumes a failed run without sending a done step again' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t -IncludeDependencies).Plan(@(New-Target -Type $script:ca -Key $script:caKey))

        $t.Fail['POST /identity/conditionalAccess/policies'] = 400
        $first = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        $first.Status | Should -Be 'failed'
        $first.Steps[0].Status | Should -Be 'verified'
        $first.Steps[1].Status | Should -Be 'failed'
        $entry = [Maester.Engine.Backup.Restore.MtRestoreJournal]::ReadJournal($store, $plan.PlanId) | Where-Object Status -EQ 'failed'
        $entry.HttpStatus | Should -Be 400
        $entry.ErrorBody | Should -Match 'Emulated failure'
        $entry.Request | Should -Be 'POST /identity/conditionalAccess/policies'

        $t.Fail.Clear(); $t.Sent.Clear()
        # Another machine opens the same store and loads the saved plan.
        $saved = [Maester.Engine.Backup.Restore.MtRestoreJournal]::LoadPlan($store, $plan.PlanId)
        $second = Invoke-TestRun -Store $store -Plan $saved -Tenant $t
        $second.Status | Should -Be 'succeeded'
        $t.Sent | Should -Be @('POST /identity/conditionalAccess/policies')
        (Get-Live -Tenant $t -Type $script:ca -Key $second.Steps[1].LiveKey).conditions.locations.excludeLocations | Should -Be @($first.Steps[0].LiveKey)
    }

    It 'does not create an object twice when a run stopped after the create was recorded' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)
        Set-Live -Tenant $t -Type $script:nl -Key $script:nlKey -Object (Get-NamedLocation)
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        [Maester.Engine.Backup.Restore.MtRestoreJournal]::SavePlan($store, $plan)
        # The earlier run created the policy and stopped before verify.
        $send = New-Sender -Tenant $t
        $created = $send.Invoke('POST', '/identity/conditionalAccess/policies', $plan.Steps[0].Requests[0].Body)
        $newKey = ($created.Body | ConvertFrom-Json).id
        $e = [Maester.Engine.Backup.Restore.MtRestoreJournalEntry]::new(); $e.StepId = 's1'; $e.Status = 'created'; $e.NewKey = $newKey
        [Maester.Engine.Backup.Restore.MtRestoreJournal]::Append($store, $plan.PlanId, $e)
        $t.Sent.Clear()

        $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        $result.Status | Should -Be 'succeeded'
        $result.Steps[0].LiveKey | Should -Be $newKey
        $t.Sent | Should -BeNullOrEmpty
    }

    It 'recreates a group and adds back its members, reporting a member that no longer exists' {
        $members = @('fa4efa4e-0000-4000-8000-00000000e001', 'fa4efa4e-dead-4000-8000-00000000e002')
        $store = New-TestStore
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = (Get-TestGroup -Members $members) })
        $t = New-FakeTenant

        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $plan.Steps.Action | Should -Be @('create', 'children')
        $plan.Steps[0].Requests[0].Body | Should -Not -Match 'members'
        $plan.Steps[1].Requests.Count | Should -Be 2
        $plan.Steps[1].Requests[0].Path | Should -Be "/groups/$($script:groupKey)/members/`$ref"

        $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        $newKey = $result.Steps[0].LiveKey
        $t.Sent | Should -Contain "POST /groups/$newKey/members/`$ref"
        $result.Steps[1].Warnings.Count | Should -Be 1
        $result.Steps[1].Warnings[0] | Should -Match '404'
        $result.Steps[1].Status | Should -Be 'verifyFailed' -Because 'the member that no longer exists cannot be added back'
    }

    It 'keeps members that are in the tenant but not in the backup, and says so' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup -Members @('fa4efa4e-0000-4000-8000-00000000e001', 'fa4efa4e-0000-4000-8000-00000000e002', 'fa4efa4e-0000-4000-8000-00000000e003'))
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $plan.Steps.Action | Should -Be @('noChange')
        $plan.Steps[0].Warnings | Should -Match '1 members in the tenant are not in the backup'
    }

    It 'does not restore a group synced from on-premises AD' {
        $store = New-TestStore
        $g = Get-TestGroup; $g.onPremisesSyncEnabled = $true
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'Synced'; Object = $g })
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant (New-FakeTenant)).Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $plan.Steps[0].Action | Should -Be 'blocked'
        $plan.Steps[0].Reason | Should -Match 'on-premises'
    }

    It 'updates the tenant-wide authorization policy' {
        $store = New-TestStore
        $backup = @{ id = 'authorizationPolicy'; allowInvitesFrom = 'adminsAndGuestInviters'; defaultUserRolePermissions = @{ allowedToCreateApps = $false } }
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:authz; Key = ''; Name = 'Authorization Policy'; Object = $backup })
        $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:authz -Key '' -Object @{ id = 'authorizationPolicy'; allowInvitesFrom = 'everyone'; defaultUserRolePermissions = @{ allowedToCreateApps = $false } }

        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:authz -Key ''))
        $plan.Steps[0].Action | Should -Be 'update'
        $plan.Steps[0].Requests[0].Path | Should -Be '/policies/authorizationPolicy/authorizationPolicy'
        $plan.Steps[0].Requests[0].Body | Should -Be '{"allowInvitesFrom":"adminsAndGuestInviters"}'
        (Invoke-TestRun -Store $store -Plan $plan -Tenant $t).Status | Should -Be 'succeeded'
    }

    It 'round-trips a plan through JSON' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t -IncludeDependencies).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        $copy = [Maester.Engine.Backup.Restore.MtRestorePlan]::FromJson($plan.ToJson())
        $copy.ToJson() | Should -Be $plan.ToJson()
        $plan.ToJson() | Should -Match '"planId"'
    }
}

Describe 'Found in a live test' {
    It 'ignores a property the tenant returns but the backup never read, so no null is sent' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        $live = Get-TestGroup; $live.creationOptions = @('ProvisionGroupHomepage'); $live['@odata.type'] = '#microsoft.graph.group'
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object $live
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $plan.Steps.Action | Should -Be @('noChange')
    }

    It 'writes nothing when only properties that can be set on create differ' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        $live = Get-TestGroup; $live.securityEnabled = $false
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object $live
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $plan.Steps[0].Action | Should -Be 'noChange'
        $plan.Steps[0].Warnings | Should -Match 'securityEnabled'
        $plan.Steps[0].Requests | Should -BeNullOrEmpty
    }

    It 'reports a read-back that throws as a failed step instead of stopping the run with an error' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t -IncludeDependencies).Plan(@(New-Target -Type $script:nl -Key $script:nlKey))
        $getLive = [Func[string, string, string]] { param($type, $key) throw 'Resource does not exist or one of its queried reference-property objects are not present.' }
        $runner = [Maester.Engine.Backup.Restore.MtRestoreRunner]::new($store, $plan, $script:recipes, (New-Sender -Tenant $t), $getLive)
        $runner.Sleep = [Action[int]] { param($ms) $null = $ms }
        $runner.VerifySeconds = 0
        $result = $runner.Run()
        $result.Status | Should -Be 'failed'
        $result.Steps[0].Status | Should -Be 'verifyFailed'
        $result.Steps[0].Message | Should -Match 'Could not read the object back'
    }

    It 'explains a write the tenant protects with an authentication context' {
        $body = '{"error":{"code":"UnknownError","message":"Bearer realm=\"\", error=\"insufficient_claims\", claims=\"eyJ\""}}'
        [Maester.Engine.Backup.Restore.MtRestoreRunner]::ErrorMessage($body) | Should -Match 'protected action'
    }
}

Describe 'MtRestoreRunner with a plan that was changed' {
    It 'refuses a request its recipe does not make' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:ca -Key $script:caKey -Object (Get-CaPolicy -State 'enabled')
        Set-Live -Tenant $t -Type $script:nl -Key $script:nlKey -Object (Get-NamedLocation)
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        $json = $plan.ToJson().Replace("/identity/conditionalAccess/policies/$($script:caKey)", '/users/fa4efa4e-0000-4000-8000-00000000e001')
        $tampered = [Maester.Engine.Backup.Restore.MtRestorePlan]::FromJson($json)
        $result = Invoke-TestRun -Store $store -Plan $tampered -Tenant $t
        $result.Status | Should -Be 'failed'
        $result.Steps[0].Message | Should -Match 'does not make'
        $t.Sent | Should -BeNullOrEmpty
    }

    It 'refuses a cmdlet parameter the recipe never writes' {
        $recipe = [Maester.Engine.Backup.Restore.MtRestoreRecipe]::Parse('{"type":"sharepoint/tenant","kind":"cmdlet","endpoint":"sharepoint","commands":{"get":"Get-PnPTenant","update":"Set-PnPTenant"},"singleton":true,"operations":["update"],"writable":["SharingCapability"]}')
        $check = [Maester.Engine.Backup.Restore.MtRestoreRunner].GetMethod('CmdletParametersAllowed', [System.Reflection.BindingFlags]'NonPublic, Static')
        $request = [Maester.Engine.Backup.Restore.MtRestoreRequest]::new()
        $request.Body = '{"SharingCapability":1}'
        $check.Invoke($null, @($recipe, $request)) | Should -BeTrue
        $request.Body = '{"SharingCapability":1,"IPAddressAllowList":"203.0.113.0/24"}'
        $check.Invoke($null, @($recipe, $request)) | Should -BeFalse
        $request.Body = '{"SharingCapability":1,"SharingCapability":2}'
        $check.Invoke($null, @($recipe, $request)) | Should -BeFalse
    }

    It 'refuses to remove a member when the plan was not made with -RemoveAdded' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup -Members @('fa4efa4e-0000-4000-8000-00000000e001', 'fa4efa4e-0000-4000-8000-00000000e002', 'fa4efa4e-0000-4000-8000-00000000e003'))
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        @($plan.Steps.Requests | Where-Object Method -EQ 'DELETE').Count | Should -Be 1
        $plan.ToJson() | Should -Match '"removeAdded": true'
        $tampered = [Maester.Engine.Backup.Restore.MtRestorePlan]::FromJson($plan.ToJson().Replace('"removeAdded": true', '"removeAdded": false'))
        $tampered.RemoveAdded | Should -BeFalse
        $result = Invoke-TestRun -Store $store -Plan $tampered -Tenant $t
        $result.Status | Should -Be 'failed'
        ($result.Steps | Where-Object Status -EQ 'failed').Message | Should -Match 'does not make'
        $t.Sent | Should -BeNullOrEmpty
    }

    It 'refuses a remove step whose recipe says nothing about removing' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:nl -Key $script:nlKey -Object (Get-NamedLocation)
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:nl -Key $script:nlKey))
        $plan.RemoveAdded = $true
        $plan.Steps[0].Action = 'remove'
        $request = [Maester.Engine.Backup.Restore.MtRestoreRequest]::new()
        $request.Method = 'DELETE'
        $request.Path = "/identity/conditionalAccess/namedLocations/$($script:nlKey)"
        $plan.Steps[0].Requests = [Maester.Engine.Backup.Restore.MtRestoreRequest[]]@($request)
        $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        $result.Status | Should -Be 'failed'
        $result.Steps[0].Message | Should -Match 'does not make'
        $t.Sent | Should -BeNullOrEmpty
    }

    It 'removes nothing added when the snapshot did not read the whole type' {
        $ras = 'entra/role-assignment-schedule'
        $kept = @{ id = 'fa4efa4ee1a001-1'; principalId = 'fa4efa4e-0000-4000-8000-00000000a001'; roleDefinitionId = 'fa4efa4e-0000-4000-8000-0000000000e1'; directoryScopeId = '/'; memberType = 'Direct'; assignmentType = 'Assigned' }
        $added = @{ id = 'fa4efa4ee1a002-1'; principalId = 'fa4efa4e-0000-4000-8000-00000000a002'; roleDefinitionId = 'fa4efa4e-0000-4000-8000-0000000000e1'; directoryScopeId = '/'; memberType = 'Direct'; assignmentType = 'Assigned' }
        foreach ($case in @(@{ Status = 'partial'; Removes = 0 }, @{ Status = 'complete'; Removes = 1 })) {
            $store = New-TestStore; $t = New-FakeTenant
            $snap = Write-TestSnapshot -Store $store -Status $case.Status -Objects @(@{ Type = $ras; Key = $kept.id; Name = $kept.id; Object = $kept })
            Set-Live -Tenant $t -Type $ras -Key $kept.id -Object $kept
            Set-Live -Tenant $t -Type $ras -Key $added.id -Object $added
            $source = New-LiveSource -Tenant $t
            $liveJson = [string[]]@($t.Live["$ras|$($kept.id)"], $t.Live["$ras|$($added.id)"])
            $source.ListLive = [Func[string, string[]]] { param($type) $liveJson }.GetNewClosure()
            $planner = [Maester.Engine.Backup.Restore.MtRestorePlanner]::new($store, $snap, $script:recipes, $source)
            $planner.RemoveAdded = $true
            $planner.CallerId = 'fa4efa4e-0000-4000-8000-0000000000ff'
            $plan = $planner.Plan(@(New-Target -Type $ras -Key ''))
            @($plan.Steps | Where-Object Action -EQ 'remove').Count | Should -Be $case.Removes -Because "the type's read was $($case.Status)"
            if ($case.Status -eq 'partial') {
                $guard = $plan.Steps | Where-Object Action -EQ 'blocked'
                $guard.Reason | Should -Match 'did not read every'
                # A plan edited to turn the blocked step into a removal is refused when it runs.
                $guard.Action = 'remove'; $guard.Key = $added.id
                $request = [Maester.Engine.Backup.Restore.MtRestoreRequest]::new()
                $request.Method = 'DELETE'; $request.Path = "/roleManagement/directory/roleAssignments/$($added.id)"
                $guard.Requests = [Maester.Engine.Backup.Restore.MtRestoreRequest[]]@($request)
                $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t -StepIds @($guard.Id)
                ($result.Steps | Where-Object Status -EQ 'failed').Message | Should -Match 'did not read every'
                $t.Sent | Should -BeNullOrEmpty
            }
            else {
                # A changed plan cannot point a remove step at an object the backup holds.
                $step = $plan.Steps | Where-Object Action -EQ 'remove'
                $step.Key = $kept.id
                $step.Requests[0].Path = "/roleManagement/directory/roleAssignments/$($kept.id)"
                $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t -StepIds @($step.Id)
                ($result.Steps | Where-Object Status -EQ 'failed').Message | Should -Match 'is in the backup'
                $plan = $planner.Plan(@(New-Target -Type $ras -Key ''))
                $step = $plan.Steps | Where-Object Action -EQ 'remove'
                $step.Requests[0].Path = "/roleManagement/directory/roleAssignments/fa4efa4ee1a003-1"
                $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t -StepIds @($step.Id)
                ($result.Steps | Where-Object Status -EQ 'failed').Message | Should -Match 'another object than its own'
                $t.Sent | Should -BeNullOrEmpty
            }
        }
    }

    It 'keeps the access of the identity running the restore and the last Global Administrator' {
        $ras = 'entra/role-assignment-schedule'; $ga = '62e90394-69f5-4237-9190-012177145e10'
        $kept = @{ id = 'fa4efa4ee1a001-1'; principalId = 'fa4efa4e-0000-4000-8000-00000000a001'; roleDefinitionId = 'fa4efa4e-0000-4000-8000-0000000000e1'; directoryScopeId = '/'; memberType = 'Direct'; assignmentType = 'Assigned' }
        $mine = @{ id = 'fa4efa4ee1a002-1'; principalId = 'fa4efa4e-0000-4000-8000-00000000a002'; roleDefinitionId = 'fa4efa4e-0000-4000-8000-0000000000e1'; directoryScopeId = '/'; memberType = 'Direct'; assignmentType = 'Assigned' }
        $ga1 = @{ id = 'fa4efa4ee9a003-1'; principalId = 'fa4efa4e-0000-4000-8000-00000000a003'; roleDefinitionId = $ga; directoryScopeId = '/'; memberType = 'Direct'; assignmentType = 'Assigned' }
        $ga2 = @{ id = 'fa4efa4ee9a004-1'; principalId = 'fa4efa4e-0000-4000-8000-00000000a004'; roleDefinitionId = $ga; directoryScopeId = '/'; memberType = 'Direct'; assignmentType = 'Assigned' }
        $store = New-TestStore; $t = New-FakeTenant
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $ras; Key = $kept.id; Name = $kept.id; Object = $kept })
        foreach ($o in $kept, $mine, $ga1, $ga2) { Set-Live -Tenant $t -Type $ras -Key $o.id -Object $o }
        $list = [Func[string, string[]]] { param($type) [string[]]@($t.Live.Keys | Where-Object { $_ -like "$type|*" } | ForEach-Object { $t.Live[$_] }) }.GetNewClosure()
        $source = New-LiveSource -Tenant $t
        $source.ListLive = $list
        $planner = [Maester.Engine.Backup.Restore.MtRestorePlanner]::new($store, $snap, $script:recipes, $source)
        $planner.RemoveAdded = $true

        # Who is signed in is not known: nothing is removed.
        $plan = $planner.Plan(@(New-Target -Type $ras -Key ''))
        @($plan.Steps | Where-Object Action -EQ 'remove').Count | Should -Be 0
        (@($plan.Steps | Where-Object Action -EQ 'blocked').Reason -join ' ') | Should -Match 'could not tell which identity'

        # Signed in as the principal of one added assignment: that one is kept, and of two added Global Administrators
        # one is kept.
        $planner.CallerId = $mine.principalId
        $plan = $planner.Plan(@(New-Target -Type $ras -Key ''))
        @($plan.Steps | Where-Object Action -EQ 'remove').Key | Should -Be @($ga1.id)
        ($plan.Steps | Where-Object Key -EQ $mine.id).Reason | Should -Match 'signed in as'
        ($plan.Steps | Where-Object Key -EQ $ga2.id).Reason | Should -Match 'no permanent Global Administrator'

        # The run checks again: someone removed the other Global Administrator after the plan was made.
        $t.Live.Remove("$ras|$($ga2.id)")
        $getLive = [Func[string, string, string]] { param($type, $key) $t.Live["$type|$key"] }.GetNewClosure()
        $runner = [Maester.Engine.Backup.Restore.MtRestoreRunner]::new($store, $plan, $script:recipes, (New-Sender -Tenant $t), $getLive)
        $runner.Sleep = [Action[int]] { param($ms) }
        $runner.VerifySeconds = 0
        $runner.ListLive = $list
        $runner.CallerId = $mine.principalId
        $result = $runner.Run()
        ($result.Steps | Where-Object Status -EQ 'failed').Message | Should -Match 'no permanent Global Administrator'
        @($t.Sent | Where-Object { $_ -like 'DELETE *' }).Count | Should -Be 0

        # A plan edited to remove the runner's own assignment is refused when it runs.
        Set-Live -Tenant $t -Type $ras -Key $ga2.id -Object $ga2
        $fresh = $planner.Plan(@(New-Target -Type $ras -Key ''))
        $tampered = [Maester.Engine.Backup.Restore.MtRestorePlan]::FromJson($fresh.ToJson().Replace($ga1.id, $mine.id))
        $runner = [Maester.Engine.Backup.Restore.MtRestoreRunner]::new($store, $tampered, $script:recipes, (New-Sender -Tenant $t), $getLive)
        $runner.Sleep = [Action[int]] { param($ms) }
        $runner.VerifySeconds = 0
        $runner.ListLive = $list
        $runner.CallerId = $mine.principalId
        $result = $runner.Run()
        ($result.Steps | Where-Object Status -EQ 'failed').Message | Should -Match 'signed in as'
        @($t.Sent | Where-Object { $_ -like 'DELETE *' }).Count | Should -Be 0
    }

    It 'refuses to remove a member the backup lists, even from a plan made with -RemoveAdded' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup -Members @('fa4efa4e-0000-4000-8000-00000000e001', 'fa4efa4e-0000-4000-8000-00000000e002', 'fa4efa4e-0000-4000-8000-00000000e003'))
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $tampered = [Maester.Engine.Backup.Restore.MtRestorePlan]::FromJson($plan.ToJson().Replace('/members/fa4efa4e-0000-4000-8000-00000000e003/', '/members/fa4efa4e-0000-4000-8000-00000000e001/'))
        $result = Invoke-TestRun -Store $store -Plan $tampered -Tenant $t
        ($result.Steps | Where-Object Status -EQ 'failed').Message | Should -Match 'which the backup lists'
        $t.Sent | Should -BeNullOrEmpty
    }

    It 'removes no members when the backup holds no member list' {
        $store = New-TestStore; $t = New-FakeTenant
        $backup = Get-TestGroup; $backup.Remove('members')
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = $backup })
        $live = Get-TestGroup; $live.Remove('members'); $live.members = @('fa4efa4e-0000-4000-8000-00000000e003')
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object $live
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        @($plan.Steps.Requests | Where-Object Method -EQ 'DELETE').Count | Should -Be 0
        ($plan.Steps.Warnings -join ' ') | Should -Match 'holds no members list'
    }

    It 'keeps the last owner when adding the owner from the backup failed' {
        $store = New-TestStore; $t = New-FakeTenant
        $backup = Get-TestGroup; $backup.owners = @('fa4efa4e-0000-4000-8000-00000000e011')
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = $backup })
        $live = Get-TestGroup; $live.owners = @('fa4efa4e-0000-4000-8000-00000000e012')
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object $live
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        @($plan.Steps.Requests | Where-Object Method -EQ 'DELETE').Count | Should -Be 1
        $t.Fail['POST */owners/$ref'] = 400
        $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        @($t.Sent | Where-Object { $_ -like 'DELETE *' }).Count | Should -Be 0
        (Get-Live -Tenant $t -Type $script:group -Key $script:groupKey).owners | Should -Be @('fa4efa4e-0000-4000-8000-00000000e012')
        ($result.Steps.Warnings -join ' ') | Should -Match 'would leave no owners'
    }

    It 'keeps the last owner when a read still lists an owner this step removed' {
        $store = New-TestStore; $t = New-FakeTenant
        $backup = Get-TestGroup; $backup.owners = @('fa4efa4e-0000-4000-8000-00000000e011')
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = $backup })
        $live = Get-TestGroup; $live.owners = @('fa4efa4e-0000-4000-8000-00000000e012', 'fa4efa4e-0000-4000-8000-00000000e013')
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object $live
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        @($plan.Steps.Requests | Where-Object Method -EQ 'DELETE').Count | Should -Be 2
        $t.Fail['POST */owners/$ref'] = 400
        # The removal succeeds, but reads keep listing the owner (a replica that has not caught up).
        $t.Fail['DELETE */owners/*'] = 204
        $null = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        @($t.Sent | Where-Object { $_ -like 'DELETE *' }).Count | Should -Be 1
    }

    It 'counts an owner whose removal found it already gone as removed' {
        $store = New-TestStore; $t = New-FakeTenant
        $backup = Get-TestGroup; $backup.owners = @('fa4efa4e-0000-4000-8000-00000000e011')
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = $backup })
        $live = Get-TestGroup; $live.owners = @('fa4efa4e-0000-4000-8000-00000000e012', 'fa4efa4e-0000-4000-8000-00000000e013')
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object $live
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $t.Fail['POST */owners/$ref'] = 400
        # The read still lists the owner, but its removal answers 404: it is gone.
        $t.Fail['DELETE */owners/*'] = 404
        $null = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        @($t.Sent | Where-Object { $_ -like 'DELETE *' }).Count | Should -Be 1
    }

    It 'removes an added owner after removing the same object as an added member' {
        $store = New-TestStore; $t = New-FakeTenant
        $a = 'fa4efa4e-0000-4000-8000-00000000e031'; $b = 'fa4efa4e-0000-4000-8000-00000000e032'
        $backup = Get-TestGroup -Members @(); $backup.owners = @($a)
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = $backup })
        $live = Get-TestGroup -Members @($a); $live.owners = @($a, $b)
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object $live
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $null = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        @($t.Sent | Where-Object { $_ -like "DELETE */members/$a/*" }).Count | Should -Be 1
        @($t.Sent | Where-Object { $_ -like "DELETE */owners/$b/*" }).Count | Should -Be 1
    }

    It 'fails a step whose removal Graph refused' {
        $store = New-TestStore; $t = New-FakeTenant
        $backup = Get-TestGroup; $backup.owners = @('fa4efa4e-0000-4000-8000-00000000e041')
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = $backup })
        $live = Get-TestGroup; $live.owners = @('fa4efa4e-0000-4000-8000-00000000e041', 'fa4efa4e-0000-4000-8000-00000000e042')
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object $live
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $t.Fail['DELETE */owners/*'] = 403
        $result = Invoke-TestRun -Store $store -Plan $plan -Tenant $t
        $result.Status | Should -Be 'failed'
    }

    It 'follows only directory lineage for a member' {
        $store = New-TestStore; $t = New-FakeTenant
        $backup = Get-TestGroup -Members @('fa4efa4e-0000-4000-8000-00000000e051')
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = $backup })
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup -Members @('fa4efa4e-0000-4000-8000-00000000e052'))
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.Lineage['sharepoint/theme|fa4efa4e-0000-4000-8000-00000000e051'] = 'fa4efa4e-0000-4000-8000-00000000e051'
        $planner.Lineage['entra/group|fa4efa4e-0000-4000-8000-00000000e051'] = 'fa4efa4e-0000-4000-8000-00000000e052'
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        @($plan.Steps.Requests | Where-Object Method).Count | Should -Be 0
    }

    It 'keeps an owner it could not read first and leaves the removal to run again' {
        $store = New-TestStore; $t = New-FakeTenant
        $backup = Get-TestGroup; $backup.owners = @('fa4efa4e-0000-4000-8000-00000000e061')
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = $backup })
        $live = Get-TestGroup; $live.owners = @('fa4efa4e-0000-4000-8000-00000000e061', 'fa4efa4e-0000-4000-8000-00000000e062')
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object $live
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $reads = @{ n = 0 }
        $getLive = [Func[string, string, string]] { param($type, $key) $reads.n++; if ($reads.n -eq 1) { throw 'Emulated read failure.' }; $t.Live["$type|$key"] }.GetNewClosure()
        $runner = [Maester.Engine.Backup.Restore.MtRestoreRunner]::new($store, $plan, $script:recipes, (New-Sender -Tenant $t), $getLive)
        $runner.Sleep = [Action[int]] { param($ms) }
        $runner.VerifySeconds = 0
        $result = $runner.Run()
        @($t.Sent | Where-Object { $_ -like 'DELETE *' }).Count | Should -Be 0
        $result.Status | Should -Be 'failed'
    }

    It 'compares -Map keys without case after the plan is saved and loaded' {
        $store = New-TestStore; $t = New-FakeTenant
        $a = 'fa4efa4e-0000-4000-8000-00000000e07a'; $b = 'fa4efa4e-0000-4000-8000-00000000e07b'; $c = 'fa4efa4e-0000-4000-8000-00000000e07c'
        $backup = Get-TestGroup; $backup.owners = @($a)
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = $backup })
        $live = Get-TestGroup; $live.owners = @($b, $c)
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object $live
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.Map[$a.ToUpperInvariant()] = $b
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $loaded = [Maester.Engine.Backup.Restore.MtRestorePlan]::FromJson($plan.ToJson())
        $result = Invoke-TestRun -Store $store -Plan $loaded -Tenant $t
        @($t.Sent | Where-Object { $_ -like "DELETE */owners/$c/*" }).Count | Should -Be 1
        $result.Status | Should -Be 'succeeded'
    }

    It 'keeps a member that an earlier restore recreated with a new id' {
        $store = New-TestStore; $t = New-FakeTenant
        $backup = Get-TestGroup -Members @('fa4efa4e-0000-4000-8000-00000000e021')
        $snap = Write-TestSnapshot -Store $store -Objects @(@{ Type = $script:group; Key = $script:groupKey; Name = 'MaesterRestoreEval Break glass'; Object = $backup })
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup -Members @('fa4efa4e-0000-4000-8000-00000000e022'))
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.Lineage['entra/group|fa4efa4e-0000-4000-8000-00000000e021'] = 'fa4efa4e-0000-4000-8000-00000000e022'
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        @($plan.Steps.Requests | Where-Object Method -EQ 'DELETE').Count | Should -Be 0
        @($plan.Steps.Requests | Where-Object Method -EQ 'POST').Count | Should -Be 0
    }

    It 'refuses a method written in lower case' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup -Members @('fa4efa4e-0000-4000-8000-00000000e001', 'fa4efa4e-0000-4000-8000-00000000e002', 'fa4efa4e-0000-4000-8000-00000000e003'))
        $planner = New-Planner -Store $store -SnapshotId $snap -Tenant $t
        $planner.RemoveAdded = $true
        $plan = $planner.Plan(@(New-Target -Type $script:group -Key $script:groupKey))
        $tampered = [Maester.Engine.Backup.Restore.MtRestorePlan]::FromJson($plan.ToJson().Replace('"method": "DELETE"', '"method": "delete"'))
        $result = Invoke-TestRun -Store $store -Plan $tampered -Tenant $t
        ($result.Steps | Where-Object Status -EQ 'failed').Message | Should -Match 'does not make'
        $t.Sent | Should -BeNullOrEmpty
    }

    It 'refuses an id segment that decodes to a dot segment' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store; $t = New-FakeTenant
        Set-Live -Tenant $t -Type $script:ca -Key $script:caKey -Object (Get-CaPolicy -State 'enabled')
        Set-Live -Tenant $t -Type $script:nl -Key $script:nlKey -Object (Get-NamedLocation)
        Set-Live -Tenant $t -Type $script:group -Key $script:groupKey -Object (Get-TestGroup)
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant $t).Plan(@(New-Target -Type $script:ca -Key $script:caKey))
        $json = $plan.ToJson().Replace("/identity/conditionalAccess/policies/$($script:caKey)", '/identity/conditionalAccess/policies/%2e%2e')
        $tampered = [Maester.Engine.Backup.Restore.MtRestorePlan]::FromJson($json)
        $result = Invoke-TestRun -Store $store -Plan $tampered -Tenant $t
        $result.Status | Should -Be 'failed'
        $result.Steps[0].Message | Should -Match 'does not make'
        $t.Sent | Should -BeNullOrEmpty
    }
}

Describe 'MtRestoreJournal' {
    It 'rejects a plan id that is not one' {
        $store = New-TestStore
        { [Maester.Engine.Backup.Restore.MtRestoreJournal]::LoadPlan($store, '../../etc') } | Should -Throw '*Not a restore plan id*'
    }

    It 'skips a journal line that a crash cut short' {
        $store = New-TestStore; $snap = New-StandardSnapshot -Store $store
        $plan = (New-Planner -Store $store -SnapshotId $snap -Tenant (New-FakeTenant) -IncludeDependencies).Plan(@(New-Target -Type $script:nl -Key $script:nlKey))
        [Maester.Engine.Backup.Restore.MtRestoreJournal]::SavePlan($store, $plan)
        $e = [Maester.Engine.Backup.Restore.MtRestoreJournalEntry]::new(); $e.StepId = 's1'; $e.Status = 'started'
        [Maester.Engine.Backup.Restore.MtRestoreJournal]::Append($store, $plan.PlanId, $e)
        Add-Content -Path (Join-Path -Path $store.Root -ChildPath "restores/$($plan.PlanId)/journal.ndjson") -Value '{"stepId":"s1","stat' -NoNewline
        $entries = [Maester.Engine.Backup.Restore.MtRestoreJournal]::ReadJournal($store, $plan.PlanId)
        $entries.Count | Should -Be 1
        [Maester.Engine.Backup.Restore.MtRestoreJournal]::ListPlans($store) | Should -Be @($plan.PlanId)
    }
}
