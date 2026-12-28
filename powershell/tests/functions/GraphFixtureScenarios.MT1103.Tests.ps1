# Vary the single-assignment regression fixture in an isolated copy for each case.
BeforeDiscovery {
    $script:Cases = @(
        @{ Name = 'one unprotected group'; Expected = 'Failed' }
        @{ Name = 'restricted management administrative unit'; Restricted = $true; Expected = 'Passed' }
        @{ Name = 'role-assignable group'; Assignable = $true; Expected = 'Passed' }
        @{ Name = 'two assignments'; Second = $true; Restricted = $true; Expected = 'Failed' }
        @{ Name = 'second assignment on the next page'; Second = $true; Restricted = $true; Paged = $true; Expected = 'Failed' }
        @{ Name = 'two unprotected groups'; Second = $true; Expected = 'Failed' }
        @{ Name = 'unauthorized'; Status = 401; Expected = 'Skipped'; Skip = 'NotAuthorized' }
        @{ Name = 'forbidden'; Status = 403; Expected = 'Skipped'; Skip = 'NotAuthorized' }
        @{ Name = 'forbidden then unprotected'; Status = 403; Second = $true; Expected = 'Failed' }
        @{ Name = 'unprotected then forbidden'; Second = $true; SecondStatus = 403; Expected = 'Failed' }
        @{ Name = 'service unavailable'; Status = 503; Expected = 'Error' }
        @{ Name = 'service unavailable then unprotected'; Status = 503; Second = $true; Expected = 'Failed' }
        @{ Name = 'missing group'; Status = 404; Expected = 'Skipped'; Skip = 'Custom' }
        @{ Name = 'missing group with a protected group'; Status = 404; Second = $true; SecondProtected = $true; Expected = 'Passed' }
        @{ Name = 'missing group and unprotected group'; Status = 404; Second = $true; Expected = 'Failed' }
        @{ Name = 'forbidden and protected group'; Status = 403; Second = $true; SecondProtected = $true; Expected = 'Skipped'; Skip = 'NotAuthorized' }
        @{ Name = 'forbidden and service unavailable'; Status = 403; Second = $true; SecondStatus = 503; Expected = 'Error' }
        @{ Name = 'empty group response'; EmptyGroup = $true; Expected = 'Error' }
        @{ Name = 'forbidden assignment list'; DeniedRead = 'list'; Expected = 'Error' }
        @{ Name = 'forbidden assignment details'; DeniedRead = 'details'; Expected = 'Error' }
        @{ Name = 'no assigned groups'; NoMembers = $true; Expected = 'Passed' }
        @{ Name = 'no assignments'; NoAssignments = $true; Expected = 'Passed' }
    )
}

BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:Source = Join-Path $PSScriptRoot '../fixtures/graph-replay/issue-3081-mt1103-unprotected'
    $script:Assignments = 'beta/deviceManagement/roleDefinitions/fa4efa4e-0000-4000-8000-000000110301/roleAssignments'
    $script:First = 'fa4efa4e-0000-4000-8000-000000110303'
    $script:Other = 'fa4efa4e-0000-4000-8000-000000110305'

    function Set-GroupFixture ($Fixture, $Id, $Status, $Restricted, $Assignable, $Label) {
        $uri = "beta/groups/$Id" + '?$select=displayName, isManagementRestricted, isAssignableToRole, id'
        if ($Status) {
            $body = @{ error = @{ code = 'TestError'; message = 'Private Graph response' } }
            $null = New-MtGraphFixture @Fixture -Uri $uri -StatusCode $Status -Response $body
        } else {
            $body = @{ id = $Id; displayName = $Label; isManagementRestricted = $Restricted; isAssignableToRole = $Assignable }
            $null = New-MtGraphFixture @Fixture -Uri $uri -Response $body
        }
    }
}

Describe 'MT.1103 Intune role assignments' {
    BeforeEach { Push-Location $TestDrive }
    AfterEach {
        $null = Disable-MtGraphFixture
        Pop-Location
    }

    It '<Name> returns <Expected>' -ForEach $script:Cases {
        $scenario = $Name.Replace(' ', '-')
        Copy-Item -LiteralPath $script:Source -Destination (Join-Path $TestDrive $scenario) -Recurse
        $fixture = @{ Path = $TestDrive; Scenario = $scenario }
        $id = 'fa4efa4e-0000-4000-8000-000000110302'
        if ($DeniedRead) {
            $uri = if ($DeniedRead -eq 'list') { $script:Assignments } else { "beta/deviceManagement/roleAssignments/$id" }
            $body = @{ error = @{ code = 'Forbidden'; message = 'Access denied.' } }
            $null = New-MtGraphFixture @fixture -Uri $uri -StatusCode 403 -Response $body
        }
        if ($NoAssignments) {
            $null = New-MtGraphFixture @fixture -Uri $script:Assignments -Response @{ value = @() }
        }
        if ($NoMembers) {
            $null = New-MtGraphFixture @fixture -Uri "beta/deviceManagement/roleAssignments/$id" -Response @{ id = $id; members = @() }
        }
        if ($EmptyGroup) {
            $null = New-MtGraphFixture @fixture -Uri ("beta/groups/$script:First" + '?$select=displayName, isManagementRestricted, isAssignableToRole, id') -Response @{}
        }
        if ($Status -or $Restricted -or $Assignable) {
            Set-GroupFixture -Fixture $fixture -Id $script:First -Status $Status -Restricted ([bool]$Restricted) -Assignable ([bool]$Assignable) -Label 'Support | [east]'
        }
        if ($Second) {
            $one = @{ id = 'fa4efa4e-0000-4000-8000-000000110302'; members = @() }
            $two = @{ id = 'fa4efa4e-0000-4000-8000-000000110304'; members = @() }
            # The old loop requested this collection with no assignment ID. Only the details contain members.
            $null = New-MtGraphFixture @fixture -Uri 'beta/deviceManagement/roleAssignments' -Response @{ value = @($one, $two) }
            $page = @{ value = @($one, $two) }
            if ($Paged) {
                $next = "https://graph.microsoft.com/$script:Assignments" + '?$skiptoken=maester-page-2'
                $page = @{ value = @($one); '@odata.nextLink' = $next }
                $null = New-MtGraphFixture @fixture -Uri $next -Response @{ value = @($two) }
            }
            $null = New-MtGraphFixture @fixture -Uri $script:Assignments -Response $page
            $null = New-MtGraphFixture @fixture -Uri "beta/deviceManagement/roleAssignments/$($two.id)" -Response @{ id = $two.id; members = @($script:Other) }
            Set-GroupFixture -Fixture $fixture -Id $script:Other -Status $SecondStatus -Restricted ([bool]$SecondProtected) -Assignable $false -Label 'West'
        }

        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $row = Invoke-MtTest -Id MT.1103 -Config @{} -WarningAction SilentlyContinue
        $row.Result | Should -Be $Expected
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        $text = $row.ResultDetail.TestResult
        if ($Skip) { $row.ResultDetail.TestSkipped | Should -Be $Skip }
        if ($Skip -eq 'Custom') {
            $row.ReasonDetail | Should -BeExactly 'None of the groups assigned to Intune RBAC roles could be found.'
        }
        if ($DeniedRead) { $row.ReasonDetail | Should -Match '403|Forbidden' }
        if ($Expected -eq 'Error') { $text = $row.ReasonDetail }
        if ($Status) {
            $text | Should -Match $script:First
            $text | Should -Match "$Status"
            $text.Contains("| $script:First |") | Should -BeFalse
        }
        if ($SecondStatus) {
            $text | Should -Match $script:Other
            $text | Should -Match "$SecondStatus"
            $text.Contains("| $script:Other |") | Should -BeFalse
        }
        if ($Expected -eq 'Failed') {
            $text.Contains('| RoleDefinitionName | GroupId | GroupDisplayName | IsManagementRestricted | IsAssignableToRole |') | Should -BeTrue
            if (-not $Status -and -not $Restricted) {
                $text.Contains("| Help \| \[desk\] | $script:First | Support \| \[east\] | False | False |") | Should -BeTrue
            }
            if ($Second -and -not $SecondStatus) { $text.Contains("| $script:Other | West | False | False |") | Should -BeTrue }
        }
        if ($Expected -eq 'Passed') { $text.Trim() | Should -Match '^Well done\.' }
        if ($NoMembers) { $text | Should -Match 'No groups' }
        if ($NoAssignments) { $text | Should -Match 'No Intune RBAC role assignments' }
        $text | Should -Not -Match 'Private Graph response'
    }
}
