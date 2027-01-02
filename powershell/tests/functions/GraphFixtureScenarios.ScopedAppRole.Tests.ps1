BeforeDiscovery {
    $script:Cases = @(
        @{ Name = 'no assignments'; Expected = 'Passed'; Reads = 3 }
        @{ Name = 'tenant and administrative unit only'; Expected = 'Passed'; Reads = 3 }
        @{ Name = 'free directory'; Expected = 'Passed'; Reads = 3 }
        @{ Name = 'group scope'; Expected = 'Passed' }
        @{ Name = 'device scope'; Expected = 'Passed' }
        @{ Name = 'ordinary application'; Expected = 'Passed' }
        @{ Name = 'delegated grant only'; Expected = 'Passed' }
        @{ Name = 'different API'; Expected = 'Passed' }
        @{ Name = 'read only'; Action = 'applications/standard/read'; Expected = 'Passed'; Reads = 4 }
        @{ Name = 'wrong resource'; Action = 'servicePrincipals/owners/update'; Expected = 'Passed' }
        @{ Name = 'single tenant'; Action = 'applications.myOrganization/owners/update'; Expected = 'Failed' }
        @{ Name = 'multi tenant'; Action = 'applications.myOrganization/owners/update'; Expected = 'Passed' }
        @{ Name = 'all tasks'; Action = 'applications/allProperties/allTasks'; Expected = 'Failed' }
        @{ Name = 'all properties'; Action = 'applications/allProperties/update'; Expected = 'Failed' }
        @{ Name = 'active'; Expected = 'Failed'; Detail = '/overview/userId/fa4efa4e-0000-4000-8000-000000000315) | Cloud Application Administrator | Active | Payroll | RoleManagement.ReadWrite.Directory' }
        @{ Name = 'eligible'; Pim = $true; Expected = 'Failed'; Detail = '| Eligible |' }
        @{ Name = 'active and eligible'; Pim = $true; Expected = 'Failed'; Reads = 9 }
        @{ Name = 'group holder'; Expected = 'Failed'; Detail = '/groupId/fa4efa4e-0000-4000-8000-000000000315) (group)'; Reads = 8 }
        @{ Name = 'unreadable holder'; Expected = 'Failed'; Detail = '[fa4efa4e-0000-4000-8000-000000000315](' }
        @{ Name = 'holder without type'; Expected = 'Failed'; Detail = '/overview/userId/fa4efa4e-0000-4000-8000-000000000315)' }
        @{ Name = 'owned applications'; Expected = 'Failed'; Detail = 'Application.ReadWrite.OwnedBy' }
        @{ Name = 'indirect'; Expected = 'Failed'; Detail = 'Application.ReadWrite.All' }
        @{ Name = 'escaped names'; Expected = 'Failed'; Detail = ') | Admin \[A\] | Active | Pay \| roll' }
        @{ Name = 'privileged directory role'; DirectoryRole = $true; Expected = 'Failed'; Detail = 'Global Administrator \(tenant-wide\)' }
        @{ Name = 'grant before group'; DirectoryRole = $true; Expected = 'Failed'; Reads = 8 }
        @{ Name = 'direct role despite denied grants'; DirectoryRole = $true; Expected = 'Failed'; Detail = 'Global Administrator' }
        @{ Name = 'group directory role'; DirectoryRole = $true; Expected = 'Failed' }
        @{ Name = 'unprivileged directory role'; DirectoryRole = $true; Expected = 'Passed' }
        @{ Name = 'limited directory role'; DirectoryRole = $true; Expected = 'Passed'; Reads = 7 }
        @{ Name = 'privileged custom role'; DirectoryRole = $true; Expected = 'Failed'; Reads = 8; Detail = 'Contoso operators \(tenant-wide\)' }
        @{ Name = 'ordinary custom role'; DirectoryRole = $true; Expected = 'Passed'; Reads = 8 }
        @{ Name = 'denied privileged roles'; DirectoryRole = $true; Expected = 'Skipped'; Reads = 8 }
        @{ Name = 'grant before direct role'; DirectoryRole = $true; Expected = 'Failed'; Reads = 8; Detail = 'RoleManagement.ReadWrite.Directory' }
        @{ Name = 'enterprise'; Enterprise = $true; Expected = 'Failed'; Detail = 'Payroll service' }
        @{ Name = 'enterprise owner'; Enterprise = $true; Action = 'servicePrincipals/owners/update'; Expected = 'Failed' }
        @{ Name = 'registration action'; Enterprise = $true; Action = 'applications/credentials/update'; Expected = 'Passed' }
        @{ Name = 'managed identity'; Enterprise = $true; Expected = 'Passed'; Reads = 5 }
        @{ Name = 'locked enterprise'; Enterprise = $true; Expected = 'Passed'; Reads = 6 }
        @{ Name = 'locked verification credentials'; Enterprise = $true; Expected = 'Passed' }
        @{ Name = 'signing only'; Enterprise = $true; Expected = 'Failed' }
        @{ Name = 'disabled lock'; Enterprise = $true; Expected = 'Failed' }
        @{ Name = 'registration despite lock'; Expected = 'Failed' }
        @{ Name = 'missing role'; Expected = 'Investigate'; Detail = '158c047a-c907-4556-b7ef-446551a6b5f7' }
        @{ Name = 'missing role then confirmed'; Expected = 'Failed'; Detail = 'could not verify' }
        @{ Name = 'deleted application'; Expected = 'Passed'; Reads = 5 }
        @{ Name = 'deleted enterprise app'; Expected = 'Investigate'; Detail = 'fa4efa4e-0000-4000-8000-000000000312' }
        @{ Name = 'no enterprise app'; Expected = 'Passed'; Reads = 6 }
        @{ Name = 'unreadable enterprise app collection'; Expected = 'Investigate'; Detail = 'Payroll'; Reads = 6 }
        @{ Name = 'ordinary foreign app'; Enterprise = $true; Expected = 'Passed' }
        @{ Name = 'missing registration'; Enterprise = $true; Expected = 'Investigate'; Detail = '/overview/userId/fa4efa4e-0000-4000-8000-000000000315) has Cloud Application Administrator (Active) on this application, which has RoleManagement.ReadWrite.Directory.' }
        @{ Name = 'deleted application then confirmed'; Expected = 'Failed'; Detail = 'Alex Example' }
        @{ Name = 'denied inventory'; Expected = 'Skipped' }
        @{ Name = 'denied grants'; Expected = 'Skipped' }
        @{ Name = 'unavailable grants'; Expected = 'Error' }
    )
}

BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:Source = Join-Path $PSScriptRoot '../fixtures/graph-replay/scoped-role-privileged-app'
    function Read-Fixture ($Pattern) {
        (Get-Content "$script:Source/graph/get_v1.0_$Pattern*.json" -Raw | ConvertFrom-Json -AsHashtable).response.body
    }
}

Describe 'MT.1327 roles limited to one application' {
    BeforeEach { Push-Location $TestDrive }
    AfterEach {
        $null = Disable-MtGraphFixture
        Pop-Location
    }

    It '<Name> returns <Expected>' -ForEach $script:Cases {
        $scenario = $Name.Replace(' ', '-')
        Copy-Item -LiteralPath $script:Source -Destination (Join-Path $TestDrive $scenario) -Recurse
        $fixture = @{ Path = $TestDrive; Scenario = $scenario }
        $assignment = (Read-Fixture 'rolemanagement_directory_roleassignments').value[0]
        $role = (Read-Fixture 'rolemanagement_directory_roledefinitions').value[0]
        $app = Read-Fixture 'directoryobjects'
        $sp = Get-ChildItem "$script:Source/graph/get_v1.0_serviceprincipals_*.json" | ForEach-Object {
            (Get-Content $_.FullName -Raw | ConvertFrom-Json -AsHashtable).response.body.value
        } | Where-Object { $_.appId -eq $app.appId }
        $grant = (Read-Fixture 'serviceprincipals_*_approleassignments').value[0]
        $assignments = @($assignment)
        $roles = @($role)
        $grants = @($grant)
        $query = '?$select=id,principalId,roleDefinitionId,directoryScopeId&expand=principal'
        $directory = 'v1.0/roleManagement/directory'
        $grantUri = "v1.0/servicePrincipals/$($sp.id)/appRoleAssignments"
        $filter = '?$filter=' + "appId eq '$($app.appId)'"
        $errorBody = @{ error = @{ code = 'TestError'; message = 'Private Graph response' } }
        if ($Action) {
            $role.isBuiltIn = $false
            $role.rolePermissions[0].allowedResourceActions = @("microsoft.directory/$Action")
        }
        if ($Enterprise) {
            $assignment.directoryScopeId = "/$($sp.id)"
            $sp.'@odata.type' = '#microsoft.graph.servicePrincipal'
        }
        if ($DirectoryRole) {
            $grants = @()
            $admin = @{ id = '62e90394-69f5-4237-9190-012177145e10'; displayName = 'Global Administrator'; isBuiltIn = $true }
            $tenant = @{ principalId = $sp.id; roleDefinitionId = $admin.id; directoryScopeId = '/' }
            if ($Name -match 'custom role') {
                $admin = @{ id = 'fa4efa4e-0000-4000-8000-000000000399'; displayName = 'Contoso operators'; isBuiltIn = $false }
                $tenant.roleDefinitionId = $admin.id
            }
            # The v1.0 definitions in this replay carry no privilege classification.
            $uri = 'beta/roleManagement/directory/roleDefinitions?$filter=isPrivileged eq true'
            if ($Name -in 'denied privileged roles', 'grant before direct role') {
                if ($Name -eq 'grant before direct role') { $grants = @($grant) }
                $null = New-MtGraphFixture @fixture -Uri $uri -StatusCode 403 -Response $errorBody
            } else {
                $privileged = @(if ($Name -notin 'unprivileged directory role', 'ordinary custom role') { $admin })
                $null = New-MtGraphFixture @fixture -Uri $uri -Response @{ value = $privileged }
            }
            if ($Name -eq 'limited directory role') { $tenant.directoryScopeId = "/administrativeUnits/$($sp.id)" }
            if ($Name -in 'group directory role', 'grant before group') {
                $tenant.principal = @{ '@odata.type' = '#microsoft.graph.group' }
                $tenant.principalId = $assignment.principalId
                $uri = "v1.0/servicePrincipals/$($sp.id)/memberOf" + '?$select=id'
                if ($Name -eq 'grant before group') {
                    $grants = @($grant)
                    $null = New-MtGraphFixture @fixture -Uri $uri -StatusCode 403 -Response $errorBody
                } else {
                    $null = New-MtGraphFixture @fixture -Uri $uri -Response @{ value = @(@{ id = $tenant.principalId }) }
                }
            }
            $assignments += $tenant
            $roles += $admin
        }
        switch ($Name) {
            'no assignments' { $assignments = @() }
            'tenant and administrative unit only' {
                $assignment.directoryScopeId = '/'
                $assignments += @{ directoryScopeId = "/administrativeUnits/$($sp.id)" }
            }
            'free directory' {
                $null = New-MtGraphFixture @fixture -Uri 'v1.0/subscribedSkus' -Response @{ value = @() }
                $assignments = @()
            }
            'group scope' { $app.'@odata.type' = '#microsoft.graph.group' }
            'device scope' { $app.'@odata.type' = '#microsoft.graph.device' }
            'ordinary application' { $grants = @() }
            'ordinary foreign app' { $grants = @() }
            'delegated grant only' {
                $grants = @()
                $null = New-MtGraphFixture @fixture -Uri "v1.0/servicePrincipals/$($sp.id)/oauth2PermissionGrants" -Response @{ value = @(@{ scope = 'RoleManagement.ReadWrite.Directory'; clientId = $sp.id }) }
            }
            'different API' { $grant.resourceId = $app.id }
            'multi tenant' { $app.signInAudience = 'AzureADMultipleOrgs' }
            'group holder' { $assignment.principal = @{ '@odata.type' = '#microsoft.graph.group'; displayName = 'Operators' } }
            'unreadable holder' { $assignment.principal.displayName = $null }
            'holder without type' { $assignment.principal.Remove('@odata.type') }
            'owned applications' { $grant.appRoleId = '18a4783c-866b-4cc7-a460-3d5e5662c884' }
            'indirect' { $grant.appRoleId = '1bfefb4e-e0b5-418b-a88f-73c46d2cc8e9' }
            'escaped names' {
                $assignment.principal.displayName = 'Alex | Lee'
                $role.displayName = 'Admin [A]'
                $app.displayName = 'Pay | roll'
            }
            'enterprise owner' { $assignment.principal = @{ '@odata.type' = '#microsoft.graph.servicePrincipal'; displayName = 'Automation' } }
            'managed identity' { $sp.servicePrincipalType = 'ManagedIdentity' }
            'locked enterprise' { $app.servicePrincipalLockConfiguration = @{ isEnabled = $true; allProperties = $true } }
            'locked verification credentials' { $app.servicePrincipalLockConfiguration = @{ isEnabled = $true; credentialsWithUsageVerify = $true } }
            'signing only' { $app.servicePrincipalLockConfiguration = @{ isEnabled = $true; credentialsWithUsageSign = $true } }
            'disabled lock' { $app.servicePrincipalLockConfiguration = @{ isEnabled = $false; allProperties = $true } }
            'registration despite lock' { $app.servicePrincipalLockConfiguration = @{ isEnabled = $true; allProperties = $true } }
            'missing role then confirmed' {
                $missing = @{} + $assignment
                $missing.roleDefinitionId = 'fa4efa4e-0000-4000-8000-000000000399'
                $assignments = @($missing, $assignment)
            }
            'deleted application then confirmed' {
                $missing = @{} + $assignment
                $missing.directoryScopeId = "/$($sp.id)"
                $assignments = @($missing, $assignment)
                $null = New-MtGraphFixture @fixture -Uri "v1.0/directoryObjects/$($sp.id)" -StatusCode 404 -Response $errorBody
            }
            'missing role' { $roles = @() }
            { $_ -in 'no enterprise app', 'unreadable enterprise app collection' } {
                $response = @{ value = @() }
                if ($Name -eq 'unreadable enterprise app collection') { $response.value = $null }
                $null = New-MtGraphFixture @fixture -Uri ('v1.0/servicePrincipals' + $filter + '&$select=id,appId,displayName,servicePrincipalType') -Response $response
            }
        }
        if ($Pim) {
            $skus = Read-Fixture 'subscribedskus'
            $plan = $skus.value[0].servicePlans[0]
            $plan.servicePlanName = 'AAD_PREMIUM_P2'
            $plan.servicePlanId = 'eec0eb4f-6444-4f95-aba0-50c24d67f998'
            $null = New-MtGraphFixture @fixture -Uri 'v1.0/subscribedSkus' -Response $skus
            $active = @()
            if ($Name -eq 'active and eligible') { $active = $assignments }
            $null = New-MtGraphFixture @fixture -Uri ("$directory/roleAssignmentScheduleInstances$query" + '&$filter=assignmentType eq ''Assigned''') -Response @{ value = $active }
            $null = New-MtGraphFixture @fixture -Uri "$directory/roleEligibilityScheduleInstances$query" -Response @{ value = $assignments }
        } elseif ($Name -eq 'denied inventory') {
            $null = New-MtGraphFixture @fixture -Uri "$directory/roleAssignments$query" -StatusCode 403 -Response $errorBody
        } else {
            $null = New-MtGraphFixture @fixture -Uri "$directory/roleAssignments$query" -Response @{ value = $assignments }
        }
        $null = New-MtGraphFixture @fixture -Uri "$directory/roleDefinitions" -Response @{ value = $roles }
        if ($Enterprise) {
            $null = New-MtGraphFixture @fixture -Uri "v1.0/directoryObjects/$($sp.id)" -Response $sp
            $registrations = @($app)
            if ($Name -in 'missing registration', 'ordinary foreign app') { $registrations = @() }
            $null = New-MtGraphFixture @fixture -Uri ('v1.0/applications' + $filter + '&$select=id,servicePrincipalLockConfiguration') -Response @{ value = $registrations }
        } elseif ($Name -eq 'deleted application') {
            $null = New-MtGraphFixture @fixture -Uri "v1.0/directoryObjects/$($app.id)" -StatusCode 404 -Response $errorBody
        } else {
            $null = New-MtGraphFixture @fixture -Uri "v1.0/directoryObjects/$($app.id)" -Response $app
        }
        if ($Name -in 'denied grants', 'direct role despite denied grants', 'unavailable grants', 'deleted enterprise app') {
            $status = switch ($Name) { 'unavailable grants' { 503 } 'deleted enterprise app' { 404 } default { 403 } }
            $null = New-MtGraphFixture @fixture -Uri $grantUri -StatusCode $status -Response $errorBody
        } else {
            $null = New-MtGraphFixture @fixture -Uri $grantUri -Response @{ value = $grants }
        }

        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $row = Invoke-MtTest -Id MT.1327 -Config @{} -WarningAction SilentlyContinue
        $state = Get-MtGraphFixtureStatus
        $state.MissingCount | Should -Be 0 -Because ($state.Missing -join ', ')
        $row.Result | Should -Be $Expected -Because "$($row.ReasonDetail) $($row.ResultDetail.TestResult)"
        $text = $row.ResultDetail.TestResult
        if ($Reads) { $state.Served | Should -Be $Reads }
        if ($Detail) { $text.Contains($Detail) | Should -BeTrue }
        if ($Name -eq 'enterprise owner') {
            $text | Should -Match 'Its holder can add a credential or an owner'
            $text | Should -Match '\[Automation\]\(\S+/objectId/fa4efa4e-0000-4000-8000-000000000315\)'
        }
        if ($Name -eq 'escaped names') { $text.Contains('| [Alex \| Lee](') | Should -BeTrue }
        if ($Name -eq 'active and eligible') {
            $text | Should -Match '\| Active \|'
            $text | Should -Match '\| Eligible \|'
        }
        if ($Name -eq 'deleted application then confirmed') { $text | Should -Not -Match 'could not verify' }
        if ($Expected -eq 'Skipped') { $row.ResultDetail.TestSkipped | Should -Be 'NotAuthorized' }
        if ($Expected -eq 'Passed') {
            $text.Trim() | Should -Match '^Well done\.'
            $text | Should -Not -Match 'Payroll|Alex Example'
        }
        $text | Should -Not -Match 'Private Graph response'
    }
}
