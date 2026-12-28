Describe 'CISA application credential restrictions' {
    BeforeAll {
        Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
        $script:fixtures = (Resolve-Path "$PSScriptRoot/../fixtures/graph-replay").Path

        function New-CredentialScope {
            [pscustomobject]@{
                passwordCredentials = @(
                    [pscustomobject]@{ restrictionType = 'passwordAddition'; state = 'enabled'; restrictForAppsCreatedAfterDateTime = $null }
                    [pscustomobject]@{ restrictionType = 'passwordLifetime'; state = 'enabled'; maxLifetime = 'P181D' }
                )
                keyCredentials      = @(
                    [pscustomobject]@{ restrictionType = 'asymmetricKeyLifetime'; state = 'enabled'; maxLifetime = 'P366D' }
                )
            }
        }

        function Get-GraphFailure ([int]$Status) {
            $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]$Status)
            [Microsoft.PowerShell.Commands.HttpResponseException]::new("Graph returned HTTP $Status.", $response)
        }

        # Replay provides the context. Mock the transport to check the enum header that fixtures do not store.
        Mock Invoke-MtGraphTransport -ModuleName Maester -MockWith { [pscustomobject]@{ value = @() } }
        Mock Invoke-MtGraphTransport -ModuleName Maester -ParameterFilter { "$Uri" -like '*beta/policies/defaultAppManagementPolicy' } -MockWith {
            if ($script:defaultError) { throw (Get-GraphFailure $script:defaultError) }
            if ($Headers['Prefer'] -ne 'include-unknown-enum-members') { throw 'Missing enum header for the default policy.' }
            $script:policy
        }
        Mock Invoke-MtGraphTransport -ModuleName Maester -ParameterFilter { "$Uri" -like '*beta/policies/appManagementPolicies' } -MockWith {
            if ($script:listError) { throw (Get-GraphFailure $script:listError) }
            if ($Headers['Prefer'] -ne 'include-unknown-enum-members') { throw 'Missing enum header for custom policies.' }
            [pscustomobject]@{ value = $script:custom }
        }
        Mock Invoke-MtGraphTransport -ModuleName Maester -ParameterFilter { "$Uri" -like '*beta/policies/appManagementPolicies/*/appliesTo*' } -MockWith {
            if ($script:assignmentError -and "$Uri" -like '*5501/appliesTo*') { throw (Get-GraphFailure $script:assignmentError) }
            [pscustomobject]@{ value = $script:assigned }
        }
    }

    BeforeEach {
        $script:policy = [pscustomobject]@{
            isEnabled                    = $true
            applicationRestrictions      = New-CredentialScope
            servicePrincipalRestrictions = New-CredentialScope
        }
        $script:custom = @()
        $script:assigned = @()
        $script:defaultError = $script:listError = $script:assignmentError = 0
        $null = Enable-MtGraphFixture -Path $script:fixtures -Mode Replay -Scenario well-configured
    }

    AfterEach { Disable-MtGraphFixture }

    It '5.<Check> returns <Expected> for <Case>' -ForEach @(
        foreach ($id in 5..7) {
            @{ Check = $id; Case = 'the minimum ISO date'; Date = '0001-01-01T00:00:00Z'; Expected = 'Passed' }
            @{ Check = $id; Case = 'the minimum ISO date without an offset'; Date = '0001-01-01T00:00:00'; Expected = 'Passed' }
            @{ Check = $id; Case = 'the minimum date with an offset'; Date = [datetimeoffset]::MinValue; Expected = 'Passed' }
            @{ Check = $id; Case = 'the minimum UTC date'; Date = [datetime]::SpecifyKind([datetime]::MinValue, [DateTimeKind]::Utc); Expected = 'Passed' }
            @{ Check = $id; Case = 'the minimum date without a time zone'; Date = [datetime]::MinValue; Expected = 'Passed' }
            @{ Check = $id; Case = 'the legacy minimum date'; Date = '/Date(-62135596800000)/'; Expected = 'Passed' }
        }
        @{ Check = 5; Case = 'both scopes with a null date'; Expected = 'Passed' }
        @{ Check = 5; Case = 'a disabled default policy'; Disabled = $true; Expected = 'Failed' }
        @{ Check = 5; Case = 'a missing restriction on service principals'; Missing = $true; Expected = 'Failed' }
        @{ Check = 5; Case = 'report mode'; State = 'audit'; Expected = 'Failed' }
        @{ Check = 5; Case = 'a future state'; State = 'unknownFutureValue'; Expected = 'Error' }
        @{ Check = 5; Case = 'older applications excluded'; Date = '2024-01-01T00:00:00Z'; Expected = 'Failed' }
        @{ Check = 5; Case = 'an unreadable date'; Date = 'not-a-date'; Expected = 'Error' }
        @{ Check = 5; Case = 'an unreadable state and a proven gap'; State = 'unknownFutureValue'; Missing = $true; Expected = 'Failed' }
        @{ Check = 6; Case = 'a full password block and no lifetime restriction'; Block = $true; Missing = $true; Expected = 'Passed' }
        @{ Check = 6; Case = '181 days without a start date'; Message = 'limit password lifetime to 180 days'; Expected = 'Passed' }
        @{ Check = 6; Case = '182 days for applications'; Lifetime = 'P182D'; Message = 'password lifetime exceeds 180 days'; Expected = 'Failed' }
        @{ Check = 6; Case = 'no lifetime limit for service principals'; Missing = $true; Expected = 'Failed' }
        @{ Check = 7; Case = '366 days without a start date'; Message = 'limit certificate lifetime to 365 days'; Expected = 'Passed' }
        @{ Check = 7; Case = '367 days for applications'; Lifetime = 'P367D'; Message = 'certificate lifetime exceeds 365 days'; Expected = 'Failed' }
        @{ Check = 7; Case = 'a malformed lifetime'; Lifetime = 'not-a-duration'; Expected = 'Error' }
        @{ Check = 7; Case = 'no certificate limit for service principals'; Missing = $true; Expected = 'Failed' }
        @{ Check = 7; Case = 'disabled certificate enforcement'; State = 'disabled'; Expected = 'Failed' }
        @{ Check = 5; Case = 'an unauthorized default read'; DefaultStatus = 401; Expected = 'Skipped' }
        @{ Check = 5; Case = 'a valid default and a forbidden custom policy list'; ListStatus = 403; Expected = 'Skipped' }
        @{ Check = 6; Case = 'a valid default and a forbidden custom policy list'; ListStatus = 403; Expected = 'Skipped' }
        @{ Check = 6; Case = 'a default password block and a forbidden custom policy list'; Block = $true; ListStatus = 403; Expected = 'Skipped' }
        @{ Check = 7; Case = 'a valid default and a forbidden custom policy list'; ListStatus = 403; Expected = 'Skipped' }
        @{ Check = 5; Case = 'a default gap before a forbidden list'; Missing = $true; ListStatus = 403; Expected = 'Failed' }
        @{ Check = 6; Case = 'a default gap before a forbidden list'; Missing = $true; ListStatus = 403; Expected = 'Failed' }
        @{ Check = 7; Case = 'a default gap before a forbidden list'; Missing = $true; ListStatus = 403; Expected = 'Failed' }
        @{ Check = 7; Case = 'a service failure'; DefaultStatus = 503; Expected = 'Error' }
    ) {
        $script:defaultError = $DefaultStatus
        $script:listError = $ListStatus
        $apps = $script:policy.applicationRestrictions
        $principals = $script:policy.servicePrincipalRestrictions
        if ($Disabled) { $script:policy.isEnabled = $false }
        if ($State) {
            if ($Check -eq 5) { $apps.passwordCredentials[0].state = $State }
            else { $apps.keyCredentials[0].state = $State }
        }
        if ($Date) {
            $rule = switch ($Check) {
                5 { $apps.passwordCredentials[0] }
                6 { $apps.passwordCredentials[1] }
                7 { $apps.keyCredentials[0] }
            }
            $rule | Add-Member -NotePropertyName restrictForAppsCreatedAfterDateTime -NotePropertyValue $Date -Force
        }
        if ($Check -eq 6 -and -not $Block) { $apps.passwordCredentials[0].state = 'disabled' }
        if ($Lifetime) {
            if ($Check -eq 6) { $apps.passwordCredentials[1].maxLifetime = $Lifetime }
            else { $apps.keyCredentials[0].maxLifetime = $Lifetime }
        }
        if ($Missing) {
            switch ($Check) {
                5 { $principals.passwordCredentials = @($principals.passwordCredentials[1]) }
                6 { $principals.passwordCredentials = @($principals.passwordCredentials[0]) }
                7 { $principals.keyCredentials = @() }
            }
        }

        $row = Invoke-MtTest -Id "CISA.MS.AAD.5.$Check" -Config @{} -WarningAction SilentlyContinue
        if ($ListStatus -and $Missing) {
            Should -Invoke Invoke-MtGraphTransport -ModuleName Maester -Exactly 0 -ParameterFilter { "$Uri" -like '*/policies/appManagementPolicies' }
        }
        if ($ListStatus -and -not $Missing) {
            $row.ResultDetail.TestResult | Should -Match 'denied access'
        }
        $row.Result | Should -Be $Expected
        if ($Message) { $row.ResultDetail.TestResult | Should -Match $Message }
        if ($Expected -in 'Passed', 'Failed') {
            $row.ResultDetail.TestResult | Should -Not -Match 'passwordAddition|passwordLifetime|asymmetricKeyLifetime|applicationRestrictions|servicePrincipalRestrictions'
        }
    }

    It '5.<Check> reports caller exemptions without changing <Expected> for <Case>' -ForEach @(
        @{ Check = 5; Case = 'the default application restriction'; Expected = 'Passed'; Target = 'For applications' }
        @{ Check = 5; Case = 'a gap in the other default scope'; Expected = 'Failed'; Target = 'For applications'; Gap = $true }
        @{ Check = 5; Case = 'a disabled default policy'; Expected = 'Failed'; Disabled = $true }
        @{ Check = 5; Case = 'a report-only restriction'; Expected = 'Failed'; Audit = $true }
        @{ Check = 6; Case = 'the default service principal restriction'; Expected = 'Passed'; Target = 'For service principals' }
        @{ Check = 7; Case = 'an assigned custom restriction'; Expected = 'Passed'; Target = 'In Pilot \[A\]' }
        @{ Check = 7; Case = 'an assigned custom gap'; Expected = 'Failed'; Target = 'In Pilot \[A\]'; Gap = $true }
        @{ Check = 7; Case = 'an unassigned restriction'; Expected = 'Passed'; Unassigned = $true }
        @{ Check = 7; Case = 'an unreadable assignment for the note only'; Expected = 'Passed'; Denied = $true }
        @{ Check = 7; Case = 'no caller exemption'; Expected = 'Passed'; NoActors = $true }
        @{ Check = 7; Case = 'a gap without a caller exemption'; Expected = 'Failed'; NoActors = $true; Gap = $true }
    ) {
        switch ($Check) {
            5 {
                $rule = $script:policy.applicationRestrictions.passwordCredentials[0]
                if ($Gap) { $script:policy.servicePrincipalRestrictions.passwordCredentials[0].state = 'disabled' }
                if ($Disabled) { $script:policy.isEnabled = $false }
                if ($Audit) { $rule.state = 'audit' }
            }
            6 {
                $script:policy.applicationRestrictions.passwordCredentials[0].state = 'disabled'
                $rule = $script:policy.servicePrincipalRestrictions.passwordCredentials[1]
            }
            7 {
                $restrictions = New-CredentialScope
                $rule = $restrictions.keyCredentials[0]
                if ($Gap) { $rule.maxLifetime = 'P367D' }
                $script:custom = @([pscustomobject]@{
                    id           = 'fa4efa4e-0000-4000-8000-000000005501'
                    displayName  = 'Pilot [A]'
                    isEnabled    = $true
                    restrictions = $restrictions
                })
                if (!$Unassigned) { $script:assigned = @([pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000005502' }) }
                if ($Denied) { $script:assignmentError = 403 }
            }
        }
        if (!$NoActors) {
            $rule | Add-Member -NotePropertyName excludeActors -NotePropertyValue ([pscustomobject]@{
                customSecurityAttributes = @([pscustomobject]@{ id = 'Ops_Bypass'; operator = 'equals'; value = 'Pilot|Apps' })
            })
        }

        $row = Invoke-MtTest -Id "CISA.MS.AAD.5.$Check" -Config @{} -WarningAction SilentlyContinue
        $row.Result | Should -Be $Expected
        $message = $row.ResultDetail.TestResult
        if ($Target) {
            $message | Should -Match ([regex]::Escape($Target) + ', .* exempts callers with the custom security attribute ' + [regex]::Escape('Ops\_Bypass equals Pilot\|Apps'))
            [regex]::Matches($message, 'exempts callers').Count | Should -Be 1
        } else {
            $message | Should -Not -Match 'exempts callers'
        }
        if ($Denied) { $message | Should -Match 'could not verify' }
        if ($NoActors -and !$Gap) {
            Should -Invoke Invoke-MtGraphTransport -ModuleName Maester -Exactly 0 -ParameterFilter { "$Uri" -like '*/appliesTo*' }
        }
    }

    It '5.<Check> returns <Expected> for <Case>' -ForEach @(
        @{ Check = 5; Case = 'an assigned password exception'; Expected = 'Failed' }
        @{ Check = 5; Case = 'an unassigned password exception'; Unassigned = $true; Expected = 'Passed' }
        @{ Check = 5; Case = 'a disabled policy'; Disabled = $true; Expected = 'Passed' }
        @{ Check = 5; Case = 'a custom date cutoff'; Cutoff = $true; Expected = 'Failed' }
        @{ Check = 6; Case = 'an assigned exception to both password rules'; Expected = 'Failed' }
        @{ Check = 6; Case = 'an assigned exception to addition with lifetime enforced'; KeepLifetime = $true; Expected = 'Passed' }
        @{ Check = 6; Case = 'a longer custom password lifetime'; Lifetime = 'P182D'; Message = 'password lifetime exceeds 180 days'; Expected = 'Failed' }
        @{ Check = 7; Case = 'a longer custom certificate lifetime'; Lifetime = 'P367D'; Message = 'certificate lifetime exceeds 365 days'; Expected = 'Failed' }
        @{ Check = 7; Case = 'a custom report-only certificate rule'; Expected = 'Failed' }
        @{ Check = 6; Case = 'a proven lifetime despite an unreadable password exception'; Status = 403; KeepLifetime = $true; Expected = 'Passed' }
        @{ Check = 7; Case = 'a forbidden assignment read'; Status = 403; Expected = 'Skipped' }
        @{ Check = 7; Case = 'an unavailable assignment read'; Status = 503; Expected = 'Error' }
        @{ Check = 7; Case = 'a known gap despite an unreadable assignment'; Status = 403; Gap = $true; Expected = 'Failed' }
    ) {
        $restrictions = New-CredentialScope
        $script:custom = @([pscustomobject]@{
            id           = 'fa4efa4e-0000-4000-8000-000000005501'
            displayName  = 'Pilot apps'
            isEnabled    = -not $Disabled
            restrictions = $restrictions
        })
        if ($Cutoff) { $restrictions.passwordCredentials[0].restrictForAppsCreatedAfterDateTime = '2025-01-01T00:00:00Z' }
        else { $restrictions.passwordCredentials[0].state = 'disabled' }
        if ($Lifetime) {
            if ($Check -eq 6) { $restrictions.passwordCredentials[1].maxLifetime = $Lifetime }
            else { $restrictions.keyCredentials[0].maxLifetime = $Lifetime }
        } elseif ($Check -eq 6 -and -not $KeepLifetime) {
            $restrictions.passwordCredentials[1].state = 'disabled'
        } elseif ($Check -eq 7) {
            $restrictions.keyCredentials[0].state = 'audit'
        }
        if ($Gap) {
            $script:custom += [pscustomobject]@{
                id           = 'fa4efa4e-0000-4000-8000-000000005503'
                displayName  = 'Assigned exception'
                isEnabled    = $true
                restrictions = $restrictions
            }
        }
        if (-not $Unassigned) { $script:assigned = @([pscustomobject]@{ id = 'fa4efa4e-0000-4000-8000-000000005502' }) }
        $script:assignmentError = $Status

        $row = Invoke-MtTest -Id "CISA.MS.AAD.5.$Check" -Config @{} -WarningAction SilentlyContinue
        $row.Result | Should -Be $Expected
        if ($Message) { $row.ResultDetail.TestResult | Should -Match $Message }
        if ($Expected -in 'Passed', 'Failed') {
            $row.ResultDetail.TestResult | Should -Not -Match 'passwordAddition|passwordLifetime|asymmetricKeyLifetime|applicationRestrictions|servicePrincipalRestrictions'
        }
        if ($Expected -eq 'Failed' -and -not $Gap) { $row.ResultDetail.TestResult | Should -Match 'Pilot apps' }
        if ($Gap) {
            $row.ResultDetail.TestResult | Should -Match 'Assigned exception'
            $row.ResultDetail.TestResult | Should -Match 'could not be verified'
        }
        if ($KeepLifetime -and $Status) { $row.ResultDetail.TestResult | Should -Match 'password addition was incomplete' }
        if ($Disabled) {
            Should -Invoke Invoke-MtGraphTransport -ModuleName Maester -Exactly 0 -ParameterFilter { "$Uri" -like '*/appliesTo*' }
        }
    }
}
