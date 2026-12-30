BeforeAll {
    Import-Module (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', 'Maester.psd1') -Force -WarningAction SilentlyContinue
    . (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath 'helpers', 'Use-MtModuleFunction.ps1')
    Use-MtModuleFunction -Name Test-MtCis365PublicGroup

    $script:financeId = '11111111-1111-1111-1111-111111111111'
    $script:salesId = '22222222-2222-2222-2222-222222222222'
    $script:privateId = '33333333-3333-3333-3333-333333333333'
    $script:unknownId = '44444444-4444-4444-4444-444444444444'

    function New-TestGroup {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper that only builds test data.')]
        param(
            [string] $Id,
            [string] $DisplayName,
            [string] $Visibility = 'Public'
        )

        [pscustomobject]@{
            id          = $Id
            displayName = $DisplayName
            visibility  = $Visibility
            groupTypes  = @('Unified')
        }
    }
}

Describe 'Test-MtCis365PublicGroup' {
    BeforeEach {
        $script:groups = @()
        Mock -ModuleName Maester Invoke-MtGraphRequest {
            $script:groups
        } -ParameterFilter {
            $RelativeUri -eq 'groups'
        }
        Mock -ModuleName Maester Add-MtTestResultDetail {}
    }

    It 'passes when the tenant has no public group' {
        $script:groups = @(
            New-TestGroup -Id $script:privateId -DisplayName 'Board' -Visibility 'Private'
        )

        Test-MtCis365PublicGroup | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -eq "Well done. Your tenant has no public 365 groups:`n`n| Display Name | Group Public |`n| --- | --- |`n"
        }
    }

    It 'fails on every public group and keeps the previous result without AllowedGroups' {
        $script:groups = @(
            New-TestGroup -Id $script:financeId -DisplayName 'Finance'
            New-TestGroup -Id $script:salesId -DisplayName 'Sales'
            New-TestGroup -Id $script:privateId -DisplayName 'Board' -Visibility 'Private'
        )

        Test-MtCis365PublicGroup | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -eq "Your tenant has 2 public 365 groups:`n`n| Display Name | Group Public |`n| --- | --- |`n| Finance | ❌ Fail |`n| Sales | ❌ Fail |`n"
        }
    }

    It 'passes when the only public group is approved, and shows it as approved' {
        $script:groups = @(
            New-TestGroup -Id $script:financeId -DisplayName 'Finance'
            New-TestGroup -Id $script:privateId -DisplayName 'Board' -Visibility 'Private'
        )

        Test-MtCis365PublicGroup -AllowedGroups $script:financeId | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like 'Well done. Your tenant has 1 public 365 group, listed in AllowedGroups:*' -and
            $Result -like '*| Display Name | Approved | Test Result |*' -and
            $Result -like '*| Finance | Yes | ✅ Pass |*' -and
            $Result -notlike '*Board*' -and
            $Result -notlike '*Note:*'
        }
    }

    It 'fails when a public group is not approved, and lists it before the approved one' {
        $script:groups = @(
            New-TestGroup -Id $script:financeId -DisplayName 'Finance'
            New-TestGroup -Id $script:salesId -DisplayName 'Sales'
        )

        Test-MtCis365PublicGroup -AllowedGroups $script:financeId | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like 'Your tenant has 2 public 365 groups, 1 of them not in AllowedGroups:*' -and
            $Result -like '*| Sales | No | ❌ Fail |*| Finance | Yes | ✅ Pass |*'
        }
    }

    It 'passes when every public group is approved' {
        $script:groups = @(
            New-TestGroup -Id $script:financeId -DisplayName 'Finance'
            New-TestGroup -Id $script:salesId -DisplayName 'Sales'
        )

        Test-MtCis365PublicGroup -AllowedGroups $script:financeId, $script:salesId | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like 'Well done. Your tenant has 2 public 365 groups, all listed in AllowedGroups:*' -and
            $Result -like '*| Finance | Yes | ✅ Pass |*' -and
            $Result -like '*| Sales | Yes | ✅ Pass |*' -and
            $Result -notlike '*❌ Fail*'
        }
    }

    It 'names an approved ID that matches no public group, without changing the result' {
        $script:groups = @(
            New-TestGroup -Id $script:financeId -DisplayName 'Finance'
            New-TestGroup -Id $script:privateId -DisplayName 'Board' -Visibility 'Private'
        )

        Test-MtCis365PublicGroup -AllowedGroups $script:financeId, $script:unknownId, $script:privateId | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like 'Well done.*' -and
            $Result -like "*AllowedGroups lists 2 IDs that match no public Microsoft 365 group: $($script:unknownId), $($script:privateId). Remove them, or check whether these groups were deleted or made private.*" -and
            $Result -notlike "*$($script:financeId)*"
        }
    }

    It 'names an unknown ID when the check fails too' {
        $script:groups = @(
            New-TestGroup -Id $script:salesId -DisplayName 'Sales'
        )

        Test-MtCis365PublicGroup -AllowedGroups $script:unknownId | Should -BeFalse
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like 'Your tenant has 1 public 365 groups:*' -and
            $Result -like '*| Sales | No | ❌ Fail |*' -and
            $Result -like "*AllowedGroups lists 1 ID that matches no public Microsoft 365 group: $($script:unknownId). Remove it, or check whether this group was deleted or made private.*"
        }
    }

    It 'matches approved IDs without case, and ignores blank and repeated entries' {
        $script:groups = @(
            New-TestGroup -Id $script:financeId -DisplayName 'Finance'
        )

        Test-MtCis365PublicGroup -AllowedGroups $script:financeId.ToUpperInvariant(), '', $script:financeId | Should -BeTrue
        Should -Invoke Add-MtTestResultDetail -ModuleName Maester -Times 1 -Exactly -ParameterFilter {
            $Result -like '*| Finance | Yes | ✅ Pass |*' -and
            $Result -notlike '*Note:*'
        }
    }

    Context 'AllowedGroups in TestSettings' {
        BeforeAll {
            function New-TestConfig {
                param([object[]] $AllowedGroups)

                [pscustomobject]@{
                    Environment  = [pscustomobject]@{
                        Services = [pscustomobject]@{ Graph = $true }
                    }
                    TestSettings = @(
                        [pscustomobject]@{
                            Id         = 'CIS.M365.1.2.1'
                            Parameters = [pscustomobject]@{
                                AllowedGroups = $AllowedGroups
                            }
                        }
                    )
                }
            }
        }

        It 'takes an entry as the ID alone or as an object with an ID and a display name' {
            $script:groups = @(
                New-TestGroup -Id $script:financeId -DisplayName 'Finance'
                New-TestGroup -Id $script:salesId -DisplayName 'Sales'
            )
            $config = New-TestConfig -AllowedGroups @(
                $script:financeId,
                [pscustomobject]@{ Id = $script:salesId; DisplayName = 'Sales' }
            )

            $row = Invoke-MtTest -Id 'CIS.M365.1.2.1' -Config $config 3>$null 6>$null
            $row.Result | Should -Be 'Passed'
            $parameter = $row.Parameters | Where-Object Name -EQ 'AllowedGroups'
            $parameter.Value | Should -Be @($script:financeId, $script:salesId)
            $parameter.Source | Should -Be 'Config'
            $parameter.Kind | Should -Be 'Entra.Group'
        }

        It 'takes the earlier name ApprovedGroups from an existing config' {
            $script:groups = @(New-TestGroup -Id $script:financeId -DisplayName 'Finance')
            $config = New-TestConfig -AllowedGroups @()
            $config.TestSettings[0].Parameters = [pscustomobject]@{ ApprovedGroups = @($script:financeId) }

            $row = Invoke-MtTest -Id 'CIS.M365.1.2.1' -Config $config 3>$null 6>$null
            $row.Result | Should -Be 'Passed'
            ($row.Parameters | Where-Object Name -EQ 'AllowedGroups').Value | Should -Be @($script:financeId)
        }

        It 'rejects an entry that is not an object ID as an invalid configuration' {
            $script:groups = @(
                New-TestGroup -Id $script:financeId -DisplayName 'Finance'
            )
            $config = New-TestConfig -AllowedGroups @('Finance')

            $row = Invoke-MtTest -Id 'CIS.M365.1.2.1' -Config $config 3>$null 6>$null
            $row.Result | Should -Be 'Error'
            $row.ReasonCode | Should -Be 'InvalidConfiguration'
        }
    }
}
