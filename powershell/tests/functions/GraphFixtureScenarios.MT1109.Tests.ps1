# Replay changes to the MT.1109 regression scenario in isolated copies.
BeforeDiscovery {
    $members = 'beta/groups/fa4efa4e-0000-4000-8000-0000000e0040/members?$select=id,accountEnabled'
    $policies = "beta/identityGovernance/entitlementManagement/accessPackageAssignmentPolicies?`$filter=accessPackage/id eq 'fa4efa4e-0000-4000-8000-0000000e0001'"
    $user = @{ '@odata.type' = '#microsoft.graph.user'; id = 'fa4efa4e-0000-4000-8000-0000000e0072' }
    $enabled = @{ '@odata.type' = '#microsoft.graph.user'; id = 'fa4efa4e-0000-4000-8000-0000000e0071'; accountEnabled = $true }
    $device = @{ '@odata.type' = '#microsoft.graph.device'; id = 'fa4efa4e-0000-4000-8000-0000000e0074' }
    $nested = @{ '@odata.type' = '#microsoft.graph.group'; id = 'fa4efa4e-0000-4000-8000-0000000e0073' }
    $errorBody = @{ error = @{ code = 'TestError'; message = 'Private Graph response' } }
    $packages = 'beta/identityGovernance/entitlementManagement/accessPackages'
    $script:Cases = @(
        @{ Case = 'no policies'; Uri = $policies; Status = 200; Body = @{ value = @() }; Expected = 'Skipped'; Detail = 'No access package policies'; NotApplicable = $true }
        @{ Case = 'approval not required'; Uri = $policies; Status = 200; Body = @{ value = @(@{ requestApprovalSettings = @{ isApprovalRequired = $false } }) }; Expected = 'Skipped'; Detail = 'No access package policies'; NotApplicable = $true }
        @{ Case = 'no packages'; Uri = $packages; Status = 200; Body = @{ value = @() }; Expected = 'Skipped'; Detail = 'No access package policies'; NotApplicable = $true }
        @{ Case = 'missing settings'; Uri = $policies; Status = 200; Body = @{ value = @(@{ requestApprovalSettings = $null }) }; Expected = 'Error'; Detail = 'approval settings' }
        @{ Case = 'empty group'; Uri = $members; Status = 200; Body = @{ value = @() }; Expected = 'Failed'; Detail = 'Group has no members' }
        @{ Case = 'device only'; Uri = $members; Status = 200; Body = @{ value = @($device) }; Expected = 'Failed'; Detail = 'Group has no user members' }
        @{ Case = 'nested group only'; Uri = $members; Status = 200; Body = @{ value = @($nested) }; Transitive = @(); Expected = 'Failed'; Detail = 'No enabled users, including nested groups' }
        @{ Case = 'nested group with an enabled member'; Uri = $members; Status = 200; Body = @{ value = @($nested) }; Transitive = @($enabled); Expected = 'Passed'; Detail = 'All approval workflows have valid approvers' }
        @{ Case = 'nested group lookup denied'; Uri = $members; Status = 200; Body = @{ value = @($nested) }; TransitiveStatus = 403; Expected = 'Skipped'; Detail = 'Graph denied access to the nested members of Team approvers' }
        @{ Case = 'nested group lookup unavailable'; Uri = $members; Status = 200; Body = @{ value = @($nested) }; TransitiveStatus = 503; Expected = 'Error'; Detail = 'Could not read the nested members of Team approvers' }
        @{ Case = 'nested member without an ID'; Uri = $members; Status = 200; Body = @{ value = @($nested) }; Transitive = @(@{ '@odata.type' = '#microsoft.graph.user' }); Expected = 'Error'; Detail = 'nested member without an ID for Team approvers' }
        @{ Case = 'nested lookup with an empty page and a next link'; Uri = $members; Status = 200; Body = @{ value = @($nested) }; Transitive = @(); TransitiveNext = $true; Expected = 'Skipped'; Detail = 'Could not read all nested members of Team approvers' }
        @{ Case = 'nested and disabled'; Uri = $members; Status = 200; Body = @{ value = @($nested, ($user + @{ accountEnabled = $false })) }; Transitive = @(); Expected = 'Failed'; Detail = 'No enabled users, including nested groups' }
        @{ Case = 'null collection'; Uri = $members; Status = 200; Body = @{ value = $null }; Expected = 'Error'; Detail = 'Could not read' }
        @{ Case = 'invalid account status'; Uri = $members; Status = 200; Body = @{ value = @(($user + @{ accountEnabled = 'true' })) }; Expected = 'Error'; Detail = 'invalid account status' }
        @{ Case = 'unknown account status'; Uri = $members; Status = 200; Body = @{ value = @($user) }; Expected = 'Investigate'; Detail = 'No enabled direct user' }
        @{ Case = 'enabled and unknown'; Uri = $members; Status = 200; Body = @{ value = @($enabled, $user) }; Expected = 'Passed'; Detail = "It also has members whose account status Graph didn't return" }
        @{ Case = 'nested and enabled'; Uri = $members; Status = 200; Body = @{ value = @($nested, $enabled) }; Expected = 'Passed'; Detail = '(?s)^(?!.*enabled direct user).*All approval workflows have valid approvers' }
        @{ Case = 'unauthorized'; Uri = $members; Status = 401; Body = $errorBody; Expected = 'Skipped'; Detail = 'Graph denied access' }
        @{ Case = 'forbidden'; Uri = $members; Status = 403; Body = $errorBody; Expected = 'Skipped'; Detail = 'Graph denied access.*Team approvers' }
        @{ Case = 'service unavailable'; Uri = $members; Status = 503; Body = $errorBody; Expected = 'Error'; Detail = 'Could not read' }
    )

    $denied = @{ '@odata.type' = '#microsoft.graph.groupMembers'; id = 'fa4efa4e-0000-4000-8000-0000000e0080'; description = 'Restricted group' }
    $team = @{ '@odata.type' = '#microsoft.graph.groupMembers'; id = 'fa4efa4e-0000-4000-8000-0000000e0040' }
    $disabled = $user + @{ accountEnabled = $false }
    $otherDisabled = @{ '@odata.type' = '#microsoft.graph.user'; id = $enabled.id; accountEnabled = $false }
    $third = "https://graph.microsoft.com/$members&`$skiptoken=maester-page-3"
    $twenty = @(1..20 | ForEach-Object {
        @{ '@odata.type' = '#microsoft.graph.user'; id = ('fa4efa4e-0000-4000-8000-0000000e{0:0000}' -f (200 + $_)); accountEnabled = $false }
    })
    $principal = @{ '@odata.type' = '#microsoft.graph.servicePrincipal'; id = $device.id; accountEnabled = $true }
    $missingType = @{ id = 'fa4efa4e-0000-4000-8000-0000000e0075' }
    $unknownType = @{ '@odata.type' = '#microsoft.graph.unknown'; id = $missingType.id }
    $invalidStatus = $user + @{ accountEnabled = 'true' }
    $statusNote = "It also has members whose account status Graph didn't return."
    $incompleteNote = 'Graph returned some members with incomplete data.'
    $script:ExpandCases = foreach ($case in @(
        @{ Name = 'a nested group across three stages'; Expanded = @($enabled, $nested); StageCount = 3; Expected = 'Passed'; NoNote = $true }
        @{ Name = 'a user without a status across three stages'; Expanded = @($enabled, $user); StageCount = 3; Expected = 'Passed'; MemberNote = $statusNote }
        @{ Name = 'an enabled user and a user without a status'; Expanded = @($user, $enabled); Expected = 'Passed'; MemberNote = $statusNote }
        @{ Name = 'an enabled user and an unknown member type'; Expanded = @($enabled, $unknownType); Expected = 'Passed'; MemberNote = $statusNote }
        @{ Name = 'an enabled user and a missing member ID'; Expanded = @($enabled, @{ '@odata.type' = '#microsoft.graph.user' }); Expected = 'Passed'; MemberNote = $incompleteNote }
        @{ Name = 'an enabled user and a missing member type'; Expanded = @($missingType, $enabled); Expected = 'Passed'; MemberNote = $incompleteNote }
        @{ Name = 'an enabled user and an invalid account status'; Expanded = @($enabled, $invalidStatus); Expected = 'Passed'; MemberNote = $incompleteNote }
        @{
            Name = 'nested and unknown members'
            Expanded = @($user, $enabled, $nested)
            Expected = 'Passed'
            MemberNote = $statusNote
        }
        @{
            Name = 'nested and incomplete members'
            Expanded = @($missingType, $nested, $enabled)
            Expected = 'Passed'
            MemberNote = $incompleteNote
        }
        @{
            Name = 'unknown and incomplete members'
            Expanded = @($missingType, $user, $enabled)
            Expected = 'Passed'
            MemberNote = "It also has members whose account status Graph didn't return and members with incomplete data from Graph."
        }
        @{
            Name = 'all three reasons in reverse order'
            Expanded = @($missingType, $user, $nested, $enabled)
            Expected = 'Passed'
            MemberNote = "It also has members whose account status Graph didn't return and members with incomplete data from Graph."
        }
        @{
            Name = 'nested and unknown members without an enabled user'
            Expanded = @($unknownType, $nested)
            Transitive = @()
            Expected = 'Investigate'
            Detail = 'No enabled user could be verified in Team .* or its nested groups.*account status not returned'
        }
        @{
            Name = 'nested and unknown members with an enabled nested user'
            Expanded = @($unknownType, $nested)
            Transitive = @($enabled)
            Expected = 'Passed'
            NoNote = $true
        }
        @{ Name = 'incomplete data without an enabled user'; Expanded = @($invalidStatus); Expected = 'Error'; Detail = 'incomplete data.*invalid account status' }
        @{ Name = 'a direct enabled user'; Expanded = @($enabled); Expected = 'Passed' }
        @{ Name = 'only disabled users'; Expanded = @($disabled); Expected = 'Failed'; Detail = 'All user members are disabled' }
        @{ Name = 'an empty group'; Expanded = @(); Expected = 'Failed'; Detail = 'Group has no members' }
        @{ Name = 'a nested group'; Expanded = @($nested); Transitive = @(); Expected = 'Failed'; Detail = 'No enabled users, including nested groups' }
        @{ Name = 'a nested group with an enabled member'; Expanded = @($nested); Transitive = @($enabled); Expected = 'Passed' }
        @{ Name = 'an enabled service principal'; Expanded = @($principal); Expected = 'Failed'; Detail = 'Group has no user members' }
        @{ Name = 'an enabled device'; Expanded = @(($device + @{ accountEnabled = $true })); Expected = 'Failed'; Detail = 'Group has no user members' }
        @{ Name = 'an enabled twentieth user'; Expanded = @($twenty[0..18]) + $enabled; Expected = 'Passed' }
        @{ Name = 'twenty disabled users'; Expanded = $twenty; Page = $twenty; Expected = 'Passed' }
        @{ Name = 'a missing account status'; Expanded = @($user); Page = @(($user + @{ accountEnabled = $true })); Expected = 'Passed' }
        @{ Name = 'a null account status'; Expanded = @(($user + @{ accountEnabled = $null })); Page = @($disabled); Expected = 'Failed'; Detail = 'All user members are disabled' }
        @{ Name = 'an unsupported expansion'; Rejected = $true; Page = @($enabled); Expected = 'Passed' }
    )) {
        $case + @{ Team = $team; MemberUri = $members; Policies = $policies; Enabled = $enabled; ErrorBody = $errorBody }
    }

    $script:PageCases = foreach ($case in @(
        @{ Name = 'enabled on page one before a 503'; First = @($enabled); Expected = 'Passed' }
        @{ Name = 'enabled on page one without a second fixture'; First = @($enabled); OmitNext = $true; Expected = 'Passed' }
        @{ Name = 'disabled on page one before a 503'; First = @($disabled); Expected = 'Skipped' }
        @{ Name = 'a page two 503 then an empty group'; First = @($disabled); OtherMembers = @(); Expected = 'Failed' }
        @{ Name = 'an empty group then a page two 503'; First = @($disabled); OtherMembers = @(); OtherFirst = $true; Expected = 'Failed' }
        @{ Name = 'a page two 503 then an enabled group'; First = @($disabled); OtherMembers = @($enabled); Expected = 'Passed' }
        @{ Name = 'enabled on page two'; First = @($disabled); Second = @{ value = @($enabled) }; Expected = 'Passed' }
        @{ Name = 'enabled on page two before a 503'; First = @($disabled); Second = @{ value = @($enabled); '@odata.nextLink' = $third }; Expected = 'Passed' }
        @{ Name = 'enabled on page two without a third fixture'; First = @($disabled); Second = @{ value = @($enabled); '@odata.nextLink' = $third }; OmitThird = $true; Expected = 'Passed' }
        @{ Name = 'a member object instead of an array on page two'; First = @($disabled); Second = @{ value = $otherDisabled }; Expected = 'Error' }
        @{ Name = 'only disabled users across pages'; First = @($disabled); Second = @{ value = @($otherDisabled) }; Expected = 'Failed' }
        @{ Name = 'incomplete packages'; Collection = $packages; First = @(); Expected = 'Error' }
        @{ Name = 'incomplete policies'; Collection = $policies; First = @(); Expected = 'Error' }
    )) {
        $uri = $case.Collection ?? $members
        $separator = if ($uri.Contains('?')) { '&' } else { '?' }
        $case + @{
            Uri = $uri
            Next = "https://graph.microsoft.com/$uri$separator`$skiptoken=maester-page-2"
            Policies = $policies
            Team = $team
            Other = @{ '@odata.type' = '#microsoft.graph.groupMembers'; id = 'fa4efa4e-0000-4000-8000-0000000e0041' }
            ErrorBody = $errorBody
        }
    }

    $manager = @{ '@odata.type' = '#microsoft.graph.requestorManager' }
    $managerStage = @{ primaryApprovers = @($manager) }
    $teamStage = @{ primaryApprovers = @($team) }
    $mixedStage = @{ primaryApprovers = @($manager, $team) }
    $sponsors = @{ primaryApprovers = @(
        @{ '@odata.type' = '#microsoft.graph.internalSponsors' }
        @{ '@odata.type' = '#microsoft.graph.externalSponsors' }
    ) }
    $script:RequestTimeCases = foreach ($case in @(
        @{ Name = 'only a manager'; Stages = @($managerStage); Expected = 'Skipped'; Note = 'Stage 1.*not evaluated.*requestorManager' }
        @{ Name = 'only sponsors'; Stages = @($sponsors); Expected = 'Skipped'; Note = 'Stage 1.*not evaluated.*internalSponsors.*externalSponsors' }
        @{ Name = 'a manager then an enabled group'; Stages = @($managerStage, $teamStage); Members = @($enabled); Expected = 'Passed'; Note = 'Stage 1.*not evaluated.*requestorManager' }
        @{ Name = 'an empty group then a manager'; Stages = @($teamStage, $managerStage); Members = @(); Expected = 'Failed'; Note = 'Stage 2.*not evaluated.*requestorManager' }
        @{ Name = 'a manager and an enabled group in one stage'; Stages = @($mixedStage); Members = @($enabled); Expected = 'Passed' }
        @{ Name = 'a manager and an empty group in one stage'; Stages = @($mixedStage); Members = @(); Expected = 'Failed' }
    )) {
        $case + @{ Policies = $policies; MemberUri = $members }
    }

    $script:StageCases = foreach ($case in @(
        @{ Name = 'empty'; Members = @(); Expected = 'Failed'; Detail = 'Group has no members' }
        @{ Name = 'disabled'; Members = @(($user + @{ accountEnabled = $false })); Expected = 'Failed'; Detail = 'All user members are disabled' }
        @{ Name = 'enabled'; Members = @($enabled); Expected = 'Passed' }
        @{ Name = 'nested'; Members = @($nested); Transitive = @(); Expected = 'Failed'; Detail = 'No enabled users, including nested groups' }
        @{ Name = 'denied members'; Denied = $true; Expected = 'Skipped'; Detail = 'Team approvers' }
        @{ Name = 'enabled in another stage'; Members = @($enabled); Separate = $true; Expected = 'Skipped' }
    )) {
        foreach ($first in $true, $false) {
            $groups = if ($first) { @($denied, $team) } else { @($team, $denied) }
            $stages = if ($case.Separate) {
                foreach ($group in $groups) { @{ primaryApprovers = @($group) } }
            } else {
                @{ primaryApprovers = $groups }
            }
            @{
                Name = $case.Name
                First = $first
                Expected = $case.Expected
                Detail = $case.Detail
                Transitive = $case.Transitive
                Policies = $policies
                Stages = @($stages)
                GroupUri = "beta/groups/$($denied.id)"
                MemberUri = $members
                MemberStatus = if ($case.Denied) { 403 } else { 200 }
                MemberBody = if ($case.Denied) { $errorBody } else { @{ value = $case.Members } }
                ErrorBody = $errorBody
            }
        }
    }
}

BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:Source = (Resolve-Path "$PSScriptRoot/../fixtures/graph-replay/mt1109-disabled-approvers").Path
    $script:ExpandQuery = '?$select=id,displayName&$expand=members($select=id,accountEnabled)'
    # A group with a nested group and no enabled direct user is checked for an enabled user at any depth.
    $script:TransitiveUri = 'beta/groups/fa4efa4e-0000-4000-8000-0000000e0040/transitiveMembers/microsoft.graph.user?$count=true&$filter=accountEnabled eq true&$select=id&$top=1'
    # Only cases that expect the nested lookup get a fixture, so an unexpected request counts as missing.
    function Add-TransitiveFixture ([string] $Path, [string] $Scenario, [object[]] $Members, [int] $Status, [bool] $HasNext) {
        if ($null -eq $Members -and !$Status) { return }
        $response = if ($Status) { @{ error = @{ code = 'TestError'; message = 'Private Graph response' } } } else { @{ value = $Members } }
        if ($HasNext) { $response['@odata.nextLink'] = "https://graph.microsoft.com/$script:TransitiveUri&`$skiptoken=maester-page-2" }
        $null = New-MtGraphFixture -Path $Path -Scenario $Scenario -Uri $script:TransitiveUri -StatusCode $(if ($Status) { $Status } else { 200 }) -Response $response
    }
}

Describe 'MT.1109 approval groups' {
    It 'handles <Name> in the expanded group' -ForEach $script:ExpandCases {
        Push-Location $TestDrive
        try {
            $scenario = "expand-$($Name.Replace(' ', '-'))"
            Copy-Item -LiteralPath $script:Source -Destination (Join-Path $TestDrive $scenario) -Recurse
            $fixture = @{ Path = $TestDrive; Scenario = $scenario }
            $stage = @{ primaryApprovers = @($Team) }
            $approval = @{ isApprovalRequired = $true; approvalStages = @($stage) * ($StageCount ?? 1) }
            $policy = @{ displayName = 'First | [second]'; requestApprovalSettings = $approval }
            $null = New-MtGraphFixture @fixture -Uri $Policies -Response @{ value = @($policy) }
            if (!$Rejected) {
                $body = @{ id = $Team.id; displayName = 'Team | [approvers]'; members = $Expanded }
                $null = New-MtGraphFixture @fixture -Uri ("beta/groups/$($Team.id)" + $script:ExpandQuery) -Response $body
            }
            if ($Page) {
                $first = @{ value = $Page }
                if ($Page.Count -eq 20) {
                    $next = "https://graph.microsoft.com/$MemberUri&`$skiptoken=maester-page-2"
                    $first['@odata.nextLink'] = $next
                    $null = New-MtGraphFixture @fixture -Uri $next -Response @{ value = @($Enabled) }
                }
                $null = New-MtGraphFixture @fixture -Uri $MemberUri -Response $first
            } else {
                # These cases must not depend on a separate members request.
                $null = New-MtGraphFixture @fixture -Uri $MemberUri -StatusCode 403 -Response $ErrorBody
            }
            Add-TransitiveFixture -Path $TestDrive -Scenario $scenario -Members $Transitive -Status $TransitiveStatus -HasNext ([bool] $TransitiveNext)
            $null = Enable-MtGraphFixture @fixture -Mode Replay
            $row = Invoke-MtTest -Id MT.1109 -Config @{} -WarningAction SilentlyContinue
            (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
            $row.Result | Should -Be $Expected
            if ($Detail) { $row.ResultDetail.TestResult | Should -Match $Detail }
            if ($MemberNote) {
                $detailText = $row.ResultDetail.TestResult
                $note = "Team \| \[approvers\] has an enabled direct user, which satisfies the stage. $MemberNote"
                [regex]::Matches($detailText, [regex]::Escape($note)).Count | Should -Be 1
            }
            if ($NoNote) { $row.ResultDetail.TestResult | Should -Not -Match 'enabled direct user' }
            if ($Expected -eq 'Failed') {
                $row.ResultDetail.TestResult.Contains('| First \| \[second\] |') | Should -BeTrue
            }
        } finally {
            $null = Disable-MtGraphFixture
            Pop-Location
        }
    }

    It '<Name> returns <Expected>' -ForEach $script:PageCases {
        Push-Location $TestDrive
        try {
            $scenario = $Name.Replace(' ', '-')
            Copy-Item -LiteralPath $script:Source -Destination (Join-Path $TestDrive $scenario) -Recurse
            $fixture = @{ Path = $TestDrive; Scenario = $scenario }
            $null = New-MtGraphFixture @fixture -Uri $Uri -Response @{ value = $First; '@odata.nextLink' = $Next }
            if ($Second) {
                $null = New-MtGraphFixture @fixture -Uri $Next -Response $Second
                if ($Second.'@odata.nextLink' -and !$OmitThird) {
                    $null = New-MtGraphFixture @fixture -Uri $Second.'@odata.nextLink' -StatusCode 503 -Response $ErrorBody
                }
            } elseif (!$OmitNext) {
                $null = New-MtGraphFixture @fixture -Uri $Next -StatusCode 503 -Response $ErrorBody
            }
            if ($null -ne $OtherMembers) {
                $groups = if ($OtherFirst) { @($Other, $Team) } else { @($Team, $Other) }
                $approval = @{ isApprovalRequired = $true; approvalStages = @(@{ primaryApprovers = $groups }) }
                $null = New-MtGraphFixture @fixture -Uri $Policies -Response @{ value = @(@{ displayName = 'Approval'; requestApprovalSettings = $approval }) }
                $null = New-MtGraphFixture @fixture -Uri "beta/groups/$($Other.id)" -Response @{ id = $Other.id; displayName = 'Other group' }
                $null = New-MtGraphFixture @fixture -Uri ("beta/groups/$($Other.id)" + $script:ExpandQuery) -Response @{ id = $Other.id; displayName = 'Other group'; members = $OtherMembers }
                $null = New-MtGraphFixture @fixture -Uri ($Uri.Replace($Team.id, $Other.id)) -Response @{ value = $OtherMembers }
            }
            Add-TransitiveFixture -Path $TestDrive -Scenario $scenario -Members $Transitive -Status $TransitiveStatus -HasNext ([bool] $TransitiveNext)
            $null = Enable-MtGraphFixture @fixture -Mode Replay
            $row = Invoke-MtTest -Id MT.1109 -Config @{} -WarningAction SilentlyContinue
            $status = Get-MtGraphFixtureStatus
            $status.MissingCount | Should -Be 0
            $row.Result | Should -Be $Expected
            if ($Expected -eq 'Skipped' -or $null -ne $OtherMembers) {
                $row.ResultDetail.TestResult | Should -Match 'Could not read all members of Team approvers'
            }
            if ($Expected -eq 'Skipped') { $row.ResultDetail.TestSkipped | Should -Be 'Custom' }
            if ($Expected -eq 'Failed') {
                $reason = if ($null -ne $OtherMembers) { 'Group has no members' } else { 'All user members are disabled' }
                $row.ResultDetail.TestResult | Should -Match $reason
            }
            $row.ResultDetail.TestResult | Should -Not -Match 'Private Graph response'
        } finally {
            $null = Disable-MtGraphFixture
            Pop-Location
        }
    }

    It 'a package with <Name> returns <Expected>' -ForEach $script:RequestTimeCases {
        Push-Location $TestDrive
        try {
            $scenario = $Name.Replace(' ', '-')
            Copy-Item -LiteralPath $script:Source -Destination (Join-Path $TestDrive $scenario) -Recurse
            $fixture = @{ Path = $TestDrive; Scenario = $scenario }
            $approval = @{ isApprovalRequired = $true; approvalStages = $Stages }
            $null = New-MtGraphFixture @fixture -Uri $Policies -Response @{ value = @(@{ displayName = 'Approval'; requestApprovalSettings = $approval }) }
            if ($null -ne $Members) {
                $null = New-MtGraphFixture @fixture -Uri $MemberUri -Response @{ value = $Members }
            }
            Add-TransitiveFixture -Path $TestDrive -Scenario $scenario -Members $Transitive -Status $TransitiveStatus -HasNext ([bool] $TransitiveNext)
            $null = Enable-MtGraphFixture @fixture -Mode Replay
            $row = Invoke-MtTest -Id MT.1109 -Config @{} -WarningAction SilentlyContinue
            (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
            $row.Result | Should -Be $Expected
            if ($Note) {
                $row.ResultDetail.TestResult | Should -Match $Note
                $row.ResultDetail.TestResult | Should -Not -Match 'All approval workflows have valid approvers'
            } else {
                $row.ResultDetail.TestResult | Should -Not -Match 'not evaluated'
            }
            if ($Expected -eq 'Skipped') {
                $row.ReasonCode | Should -Be 'NotApplicable'
                $row.ResultDetail.TestSkipped | Should -Be 'NotApplicable'
                $row.ResultDetail.TestResult | Should -Match 'No approval stages can be evaluated'
            }
        } finally {
            $null = Disable-MtGraphFixture
            Pop-Location
        }
    }

    It '<Name> with a denied group first = <First> returns <Expected>' -ForEach $script:StageCases {
        Push-Location $TestDrive
        try {
            $scenario = "stage-$($Name.Replace(' ', '-'))-$First"
            Copy-Item -LiteralPath $script:Source -Destination (Join-Path $TestDrive $scenario) -Recurse
            $fixture = @{ Path = $TestDrive; Scenario = $scenario }
            $approval = @{ isApprovalRequired = $true; approvalStages = $Stages }
            $null = New-MtGraphFixture @fixture -Uri $Policies -Response @{ value = @(@{ displayName = 'Approval'; requestApprovalSettings = $approval }) }
            $null = New-MtGraphFixture @fixture -Uri $GroupUri -StatusCode 403 -Response $ErrorBody
            $null = New-MtGraphFixture @fixture -Uri ($GroupUri + $script:ExpandQuery) -StatusCode 403 -Response $ErrorBody
            $null = New-MtGraphFixture @fixture -Uri $MemberUri -StatusCode $MemberStatus -Response $MemberBody
            Add-TransitiveFixture -Path $TestDrive -Scenario $scenario -Members $Transitive -Status $TransitiveStatus -HasNext ([bool] $TransitiveNext)
            $null = Enable-MtGraphFixture @fixture -Mode Replay
            $row = Invoke-MtTest -Id MT.1109 -Config @{} -WarningAction SilentlyContinue
            (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
            $row.Result | Should -Be $Expected
            $row.ResultDetail.TestResult | Should -Match 'Graph denied access.*Restricted group'
            if ($Detail) { $row.ResultDetail.TestResult | Should -Match $Detail }
            $row.ResultDetail.TestResult | Should -Not -Match 'Private Graph response'
        } finally {
            $null = Disable-MtGraphFixture
            Pop-Location
        }
    }

    It '<Case> returns <Expected>' -ForEach $script:Cases {
        Push-Location $TestDrive
        try {
            $scenario = $Case.Replace(' ', '-')
            Copy-Item -LiteralPath $script:Source -Destination (Join-Path $TestDrive $scenario) -Recurse
            $null = New-MtGraphFixture -Path $TestDrive -Scenario $scenario -Uri $Uri -StatusCode $Status -Response $Body
            Add-TransitiveFixture -Path $TestDrive -Scenario $scenario -Members $Transitive -Status $TransitiveStatus -HasNext ([bool] $TransitiveNext)
            $null = Enable-MtGraphFixture -Mode Replay -Path $TestDrive -Scenario $scenario
            $row = Invoke-MtTest -Id MT.1109 -Config @{} -WarningAction SilentlyContinue
            (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
            $row.Result | Should -Be $Expected
            $row.ResultDetail.TestResult | Should -Match $Detail
            if ($NotApplicable) {
                $row.ReasonCode | Should -Be 'NotApplicable'
                $row.ResultDetail.TestSkipped | Should -Be 'NotApplicable'
            }
            $row.ResultDetail.TestResult | Should -Not -Match 'Private Graph response'
        } finally {
            $null = Disable-MtGraphFixture
            Pop-Location
        }
    }
}
