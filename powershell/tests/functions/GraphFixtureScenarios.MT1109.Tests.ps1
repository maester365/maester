# Change one Graph response in an isolated copy of the MT.1109 regression scenario.
BeforeDiscovery {
    $members = 'beta/groups/fa4efa4e-0000-4000-8000-0000000e0040/members?$select=id,accountEnabled'
    $policies = "beta/identityGovernance/entitlementManagement/accessPackageAssignmentPolicies?`$filter=accessPackage/id eq 'fa4efa4e-0000-4000-8000-0000000e0001'"
    $user = @{ '@odata.type' = '#microsoft.graph.user'; id = 'fa4efa4e-0000-4000-8000-0000000e0072' }
    $enabled = @{ '@odata.type' = '#microsoft.graph.user'; id = 'fa4efa4e-0000-4000-8000-0000000e0071'; accountEnabled = $true }
    $device = @{ '@odata.type' = '#microsoft.graph.device'; id = 'fa4efa4e-0000-4000-8000-0000000e0074' }
    $nested = @{ '@odata.type' = '#microsoft.graph.group'; id = 'fa4efa4e-0000-4000-8000-0000000e0073' }
    $errorBody = @{ error = @{ code = 'TestError'; message = 'Private Graph response' } }
    $script:Cases = @(
        @{ Case = 'no policies'; Uri = $policies; Status = 200; Body = @{ value = @() }; Expected = 'Skipped'; Detail = 'No access package policies' }
        @{ Case = 'missing settings'; Uri = $policies; Status = 200; Body = @{ value = @(@{ requestApprovalSettings = $null }) }; Expected = 'Error'; Detail = 'approval settings' }
        @{ Case = 'empty group'; Uri = $members; Status = 200; Body = @{ value = @() }; Expected = 'Failed'; Detail = 'Group has no members' }
        @{ Case = 'device only'; Uri = $members; Status = 200; Body = @{ value = @($device) }; Expected = 'Failed'; Detail = 'Group has no user members' }
        @{ Case = 'nested group only'; Uri = $members; Status = 200; Body = @{ value = @($nested) }; Expected = 'Investigate'; Detail = 'whether nested group members can approve' }
        @{ Case = 'nested and disabled'; Uri = $members; Status = 200; Body = @{ value = @($nested, ($user + @{ accountEnabled = $false })) }; Expected = 'Investigate'; Detail = 'contains a nested group and only disabled direct users\. Verify whether nested group members can approve' }
        @{ Case = 'null collection'; Uri = $members; Status = 200; Body = @{ value = $null }; Expected = 'Error'; Detail = 'Could not read' }
        @{ Case = 'invalid account status'; Uri = $members; Status = 200; Body = @{ value = @(($user + @{ accountEnabled = 'true' })) }; Expected = 'Error'; Detail = 'invalid account status' }
        @{ Case = 'unknown account status'; Uri = $members; Status = 200; Body = @{ value = @($user) }; Expected = 'Investigate'; Detail = 'No enabled direct user' }
        @{ Case = 'enabled and unknown'; Uri = $members; Status = 200; Body = @{ value = @($enabled, $user) }; Expected = 'Passed'; Detail = 'Some other members could not be verified' }
        @{ Case = 'nested and enabled'; Uri = $members; Status = 200; Body = @{ value = @($nested, $enabled) }; Expected = 'Passed'; Detail = 'Some other members could not be verified' }
        @{ Case = 'unauthorized'; Uri = $members; Status = 401; Body = $errorBody; Expected = 'Skipped'; Detail = 'Graph denied access' }
        @{ Case = 'forbidden'; Uri = $members; Status = 403; Body = $errorBody; Expected = 'Skipped'; Detail = 'Graph denied access' }
        @{ Case = 'service unavailable'; Uri = $members; Status = 503; Body = $errorBody; Expected = 'Error'; Detail = 'Could not read' }
    )
}

BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:Source = (Resolve-Path "$PSScriptRoot/../fixtures/graph-replay/mt1109-disabled-approvers").Path
}

Describe 'MT.1109 approval groups' {
    It '<Case> returns <Expected>' -ForEach $script:Cases {
        Push-Location $TestDrive
        try {
            $scenario = $Case.Replace(' ', '-')
            Copy-Item -LiteralPath $script:Source -Destination (Join-Path $TestDrive $scenario) -Recurse
            $null = New-MtGraphFixture -Path $TestDrive -Scenario $scenario -Uri $Uri -StatusCode $Status -Response $Body
            $null = Enable-MtGraphFixture -Mode Replay -Path $TestDrive -Scenario $scenario
            $row = Invoke-MtTest -Id MT.1109 -Config @{} -WarningAction SilentlyContinue
            (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
            $row.Result | Should -Be $Expected
            $row.ResultDetail.TestResult | Should -Match $Detail
            $row.ResultDetail.TestResult | Should -Not -Match 'Private Graph response'
        } finally {
            $null = Disable-MtGraphFixture
            Pop-Location
        }
    }
}
