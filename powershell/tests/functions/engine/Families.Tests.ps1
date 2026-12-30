BeforeAll {
    Import-Module "$PSScriptRoot/../../../Maester.psd1" -Force -WarningAction SilentlyContinue

    # The five built-in families (design section 10) run offline: Graph is forced connected through the run
    # config, licences stay Unknown (never a skip), and the data each instance source reads is mocked.
    $script:runConfig = [pscustomobject]@{ Environment = [pscustomobject]@{ Services = [pscustomobject]@{ Graph = $true } } }

    # The 2.x result row's Id and Title from an expanded It name (ConvertTo-MtMaesterResult): strip the
    # "See https" suffix, then split on the first colon.
    function ConvertFrom-ItName {
        param([string] $Name)
        $start = $Name.IndexOf('See https')
        if ($start -gt 0) { $Name = $Name.Substring(0, $start).Trim() }
        $colon = $Name.IndexOf(':')
        [pscustomobject]@{ Id = $Name.Substring(0, $colon).Trim(); Title = $Name.Substring($colon + 1).Trim() }
    }

    function Invoke-Family {
        param([string] $Id, [object] $Config = $script:runConfig, [hashtable] $Parameter = @{})
        Push-Location $TestDrive
        try { @(Invoke-MtTest -Id $Id -Config $Config -Parameter $Parameter 3>$null 6>$null) } finally { Pop-Location }
    }
}

Describe 'Built-in families' {
    BeforeAll {
        # Isolate from the shipped maester-config.json: its 2.x rows (MT.1033.0, MT.1059, ...) are parent or
        # instance settings under the native engine and would override the severities checked here.
        Mock -ModuleName Maester Get-MtShippedMaesterConfig { [pscustomobject]@{} }
    }

    Context 'MT.1024 (Entra recommendations)' {
        BeforeAll {
            $script:recommendations = @(
                @{ id = '11111111-2222-3333-4444-555555555555_userRiskPolicy'; displayName = 'Protect your users from risky sign-ins'; priority = 'high'; status = 'active'; recommendationType = 'userRiskPolicy'; impactedResources = @(@{ status = 'active'; displayName = 'Adele'; subjectId = 'u1' }); insights = 'x'; benefits = 'b'; actionSteps = @() }
                @{ id = '11111111-2222-3333-4444-555555555555_mfaRegistrationV2'; displayName = 'Require multifactor authentication'; priority = 'medium'; status = 'completedBySystem'; recommendationType = 'mfaRegistrationV2'; impactedResources = @(); insights = 'y'; benefits = 'b'; actionSteps = @() }
                @{ id = '11111111-2222-3333-4444-555555555555_staleApps'; displayName = 'Remove unused applications'; priority = 'low'; status = 'dismissed'; recommendationType = 'staleApps'; impactedResources = @(); insights = 'z'; benefits = 'b'; actionSteps = @() }
            )
            Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = $script:recommendations } } -ParameterFilter { $RelativeUri -like 'directory/recommendations*' }
            Mock -ModuleName Maester Get-MtLicenseInformation { 'P2' }
            Mock -ModuleName Maester Get-MtEmergencyAccessAccount { }
            $script:rows = Invoke-Family 'MT.1024'
        }

        It 'Produces the 2.x instance IDs, titles and severities' {
            $textInfo = (Get-Culture).TextInfo
            foreach ($r in $script:recommendations) {
                # The 2.x It name, with the expressions of Test-EntraRecommendations.Tests.ps1.
                $legacy = ConvertFrom-ItName "MT.1024.$($r.id -replace '^[^_]+_', ''): $($r.displayName). See https://maester.dev/docs/tests/MT.1024"
                $row = $script:rows | Where-Object Id -EQ $legacy.Id
                $row | Should -HaveCount 1 -Because $legacy.Id
                $row.Title | Should -BeExactly $legacy.Title
                $row.Severity | Should -BeExactly $textInfo.ToTitleCase($r.priority)
                $row.ParentId | Should -Be 'MT.1024'
                $row.Tag | Should -Contain $r.recommendationType
            }
        }

        It 'Keeps the 2.x verdicts' {
            ($script:rows | Where-Object Id -EQ 'MT.1024.userRiskPolicy').Result | Should -Be 'Failed'
            ($script:rows | Where-Object Id -EQ 'MT.1024.mfaRegistrationV2').Result | Should -Be 'Passed'
            ($script:rows | Where-Object Id -EQ 'MT.1024.staleApps').Result | Should -Be 'Skipped'
        }

        It 'Names the Secure Score improvement action of a recommendation that checks the same thing' {
            $mfa = $script:rows | Where-Object Id -EQ 'MT.1024.mfaRegistrationV2'
            @($mfa.Control) | Should -Contain 'secure-score:MFARegistrationV2'
            $mfa.Benchmark.Framework | Should -Be 'secure-score'
            $mfa.Benchmark.Requirement | Should -BeExactly 'MFARegistrationV2'
            # userRiskPolicy passes on break-glass accounts alone, which the action does not; staleApps has no action.
            foreach ($id in 'MT.1024.userRiskPolicy', 'MT.1024.staleApps') {
                @(($script:rows | Where-Object Id -EQ $id).Control) -like 'secure-score:*' | Should -BeNullOrEmpty -Because $id
            }
        }
    }

    Context 'MT.1024 (break-glass-aware recommendations)' {
        BeforeAll {
            $script:breakGlass = '00000000-0000-0000-0000-0000000000b1'
            $bgResource = @{ status = 'active'; displayName = 'Break Glass 1'; subjectId = $script:breakGlass }
            $userResource = @{ status = 'active'; displayName = 'Adele'; subjectId = 'u1' }
            $script:recommendations = @(
                @{ id = '11111111-2222-3333-4444-555555555555_adminMFAV2'; displayName = 'Require multifactor authentication for administrative roles'; priority = 'high'; status = 'active'; recommendationType = 'adminMFAV2'; impactedResources = @($bgResource); insights = 'x'; benefits = 'b'; actionSteps = @() }
                @{ id = '11111111-2222-3333-4444-555555555555_signinRiskPolicy'; displayName = 'Protect all users with a sign-in risk policy'; priority = 'high'; status = 'active'; recommendationType = 'signinRiskPolicy'; impactedResources = @($bgResource, $userResource); insights = 'x'; benefits = 'b'; actionSteps = @() }
                @{ id = '11111111-2222-3333-4444-555555555555_mfaRegistrationV2'; displayName = 'Require multifactor authentication'; priority = 'medium'; status = 'active'; recommendationType = 'mfaRegistrationV2'; impactedResources = @($bgResource); insights = 'y'; benefits = 'b'; actionSteps = @() }
            )
            Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = $script:recommendations } } -ParameterFilter { $RelativeUri -like 'directory/recommendations*' }
            Mock -ModuleName Maester Get-MtLicenseInformation { 'P2' }
            Mock -ModuleName Maester Get-MtEmergencyAccessAccount { [pscustomobject]@{ ObjectId = '00000000-0000-0000-0000-0000000000b1' } }
            $script:rows = Invoke-Family 'MT.1024'
        }

        It 'Passes adminMFAV2 when the only impacted resource is a configured break-glass account' {
            ($script:rows | Where-Object Id -EQ 'MT.1024.adminMFAV2').Result | Should -Be 'Passed'
        }

        It 'Fails a break-glass-aware recommendation when a non break-glass account is still impacted' {
            ($script:rows | Where-Object Id -EQ 'MT.1024.signinRiskPolicy').Result | Should -Be 'Failed'
        }

        It 'Does not apply the break-glass exclusion to other recommendation types' {
            ($script:rows | Where-Object Id -EQ 'MT.1024.mfaRegistrationV2').Result | Should -Be 'Failed'
        }
    }

    Context 'MT.1033 and MT.1034 (Conditional Access What If, per user)' {
        BeforeAll {
            $script:members = @(
                @{ id = '00000000-0000-0000-0000-000000000000'; userPrincipalName = 'adele@contoso.com'; userType = 'Member' }
                @{ id = '00000000-0000-0000-0000-0000000000b1'; userPrincipalName = 'breakglass1@contoso.com'; userType = 'Member' }
                @{ id = '00000000-0000-0000-0000-000000000002'; userPrincipalName = 'alex@contoso.com'; userType = 'Member' }
            )
            $script:emergency = @(
                @{ id = '00000000-0000-0000-0000-0000000000b1'; userPrincipalName = 'breakglass1@contoso.com'; userType = 'EmergencyAccess' }
                @{ id = '00000000-0000-0000-0000-0000000000b2'; userPrincipalName = 'breakglass2@contoso.com'; userType = 'EmergencyAccess' }
            )
            Mock -ModuleName Maester Get-MtUser { $script:members } -ParameterFilter { $UserType -eq 'Member' }
            Mock -ModuleName Maester Get-MtEmergencyAccessUser { $script:emergency }
            Mock -ModuleName Maester Test-MtCaWIFBlockLegacyAuthentication { $UserId -ne '00000000-0000-0000-0000-000000000002' }
            Mock -ModuleName Maester Test-MtConditionalAccessWhatIf { if ($UserId -eq '00000000-0000-0000-0000-0000000000b2') { [pscustomobject]@{ id = 'p1'; displayName = 'Block all'; policyApplies = $true } } }
            $script:rows1033 = Invoke-Family 'MT.1033'
            $script:rows1034 = Invoke-Family 'MT.1034' -Parameter @{ EmergencyAccessAccounts = @(@{ Id = '00000000-0000-0000-0000-0000000000b1'; Type = 'User' }) }
        }

        It 'Produces the 2.x MT.1033 instance IDs and titles (emergency access users excluded)' {
            # 2.x: $RegularUsers (members minus emergency access users) and "MT.1033.$($RegularUsers.IndexOf($_)): ..."
            $regular = @($script:members | Where-Object { $_.id -notin $script:emergency.id })
            $expected = foreach ($u in $regular) { ConvertFrom-ItName "MT.1033.$($regular.IndexOf($u)): User should be blocked from using legacy authentication ($($u.userPrincipalName))" }
            @($script:rows1033.Id) | Should -Be @($expected.Id)
            @($script:rows1033.Title) | Should -Be @($expected.Title)
            $script:rows1033.Severity | Sort-Object -Unique | Should -Be 'High'
            ($script:rows1033 | Where-Object Id -EQ 'MT.1033.0').Result | Should -Be 'Passed'
            ($script:rows1033 | Where-Object Id -EQ 'MT.1033.1').Result | Should -Be 'Failed'
        }

        It 'Produces the 2.x MT.1034 instance IDs and titles' {
            $expected = foreach ($u in $script:emergency) { ConvertFrom-ItName "MT.1034.$($script:emergency.IndexOf($u)): Emergency access users should not be blocked ($($u.userPrincipalName))" }
            @($script:rows1034.Id) | Should -Be @($expected.Id)
            @($script:rows1034.Title) | Should -Be @($expected.Title)
            $script:rows1034.Severity | Sort-Object -Unique | Should -Be 'High'
            ($script:rows1034 | Where-Object Id -EQ 'MT.1034.0').Result | Should -Be 'Passed'
            ($script:rows1034 | Where-Object Id -EQ 'MT.1034.1').Result | Should -Be 'Failed'
        }
    }

    Context 'Emergency access settings in family sources' {
        BeforeAll {
            $script:members = @(
                @{ id = 'fa4efa4e-0000-4000-8000-000000000001'; userPrincipalName = 'first@contoso.com' }
                @{ id = 'fa4efa4e-0000-4000-8000-000000000002'; userPrincipalName = 'second@contoso.com' }
            )
            Mock -ModuleName Maester Get-MtUser { $script:members }
            Mock -ModuleName Maester Get-MtEmergencyAccessUser {
                foreach ($entry in $Account) { $script:members | Where-Object id -eq $entry.Id }
            }
            Mock -ModuleName Maester Test-MtCaWIFBlockLegacyAuthentication { $true }
            Mock -ModuleName Maester Test-MtConditionalAccessWhatIf { }
        }

        It '<Id> expands with the <Source> emergency accounts' -ForEach @(
            @{ Id = 'MT.1033'; Source = 'global setting'; Expected = 'second@contoso.com'; Mode = 'Global' }
            @{ Id = 'MT.1034'; Source = 'global setting'; Expected = 'first@contoso.com'; Mode = 'Global' }
            @{ Id = 'MT.1033'; Source = 'test setting'; Expected = 'first@contoso.com'; Mode = 'Config' }
            @{ Id = 'MT.1034'; Source = 'test setting'; Expected = 'second@contoso.com'; Mode = 'Config' }
            @{ Id = 'MT.1033'; Source = 'parameter override'; Expected = 'second@contoso.com'; Mode = 'Parameter' }
            @{ Id = 'MT.1034'; Source = 'parameter override'; Expected = 'first@contoso.com'; Mode = 'Parameter' }
        ) {
            $first = @(@{ Id = 'fa4efa4e-0000-4000-8000-000000000001'; Type = 'User' })
            $second = @(@{ Id = 'fa4efa4e-0000-4000-8000-000000000002'; Type = 'User' })
            $config = @{
                Environment = @{ Services = @{ Graph = $true } }
                GlobalSettings = @{ EmergencyAccessAccounts = $first }
            }
            if ($Mode -in 'Config', 'Parameter') {
                $config.TestSettings = @(@{ Id = $Id; Parameters = @{ EmergencyAccessAccounts = $second } })
            }
            $override = if ($Mode -eq 'Parameter') { @{ EmergencyAccessAccounts = $first } } else { @{} }
            $rows = Invoke-Family $Id -Config $config -Parameter $override
            $rows | Should -HaveCount 1
            $rows[0].Result | Should -Be 'Passed'
            $rows[0].Title | Should -Match $Expected
            ($rows[0].Parameters | Where-Object Name -eq 'EmergencyAccessAccounts').Source | Should -Be $(if ($Mode -eq 'Global') { 'Setting' } else { $Mode })
        }

        It 'Honors an empty test override instead of the global accounts' {
            $config = @{
                Environment = @{ Services = @{ Graph = $true } }
                GlobalSettings = @{ EmergencyAccessAccounts = @(@{ Id = 'fa4efa4e-0000-4000-8000-000000000001'; Type = 'User' }) }
                TestSettings = @(@{ Id = 'MT.1034'; Parameters = @{ EmergencyAccessAccounts = @() } })
            }
            $rows = Invoke-Family 'MT.1034' -Config $config
            $rows | Should -HaveCount 1
            $rows[0].Result | Should -Be 'Skipped'
            $rows[0].ReasonCode | Should -Be 'TestSkipped'
            $rows[0].ReasonDetail | Should -Match '^No emergency access accounts are configured'
            $rows[0].ReasonDetail | Should -Match 'https://maester.dev/docs/configuration/emergency-access-accounts'
        }
    }

    Context 'MT.1059 (Defender for Identity health issues)' {
        BeforeAll {
            $script:healthIssues = @(
                @{ displayName = 'Sensor stopped'; severity = 'high'; status = 'open'; createdDateTime = '2026-01-02'; domainNames = @(); sensorDNSNames = @('dc1.contoso.com'); recommendations = @('Restart the sensor'); additionalInformation = $null }
                @{ displayName = 'Sensor stopped'; severity = 'high'; status = 'closed'; createdDateTime = '2026-01-01'; domainNames = @(); sensorDNSNames = @('dc2.contoso.com'); recommendations = @('Restart the sensor'); additionalInformation = $null }
                @{ displayName = 'Auditing not configured'; severity = 'low'; status = 'closed'; createdDateTime = '2026-01-01'; domainNames = @('contoso.com'); sensorDNSNames = @(); recommendations = @('Configure auditing'); additionalInformation = $null }
            )
            Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = $script:healthIssues } } -ParameterFilter { $RelativeUri -eq 'security/identities/healthIssues' }
            $script:rows = Invoke-Family 'MT.1059'
        }

        It 'Produces the 2.x instance IDs, titles and severities' {
            $md5 = [System.Security.Cryptography.MD5]::Create()
            $textInfo = (Get-Culture).TextInfo
            foreach ($name in ($script:healthIssues.displayName | Sort-Object -Unique)) {
                $hash = [System.BitConverter]::ToString($md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($name))).ToLower() -replace '-', ''
                $legacy = ConvertFrom-ItName "MT.1059.$($hash): MDI Health Issues - $($name). See https://maester.dev/docs/tests/MT.1059"
                $row = $script:rows | Where-Object Id -EQ $legacy.Id
                $row | Should -HaveCount 1 -Because $legacy.Id
                $row.Title | Should -BeExactly $legacy.Title
                $severity = $textInfo.ToTitleCase(($script:healthIssues | Where-Object displayName -EQ $name | Select-Object -First 1).severity)
                $row.Severity | Should -BeExactly $severity
                $row.Tag | Should -Contain "Severity:$severity"
                $row.Tag | Should -Contain $name
            }
        }

        It 'Fails an issue with an open sensor and passes a resolved one' {
            ($script:rows | Where-Object Title -Like '*Sensor stopped*').Result | Should -Be 'Failed'
            ($script:rows | Where-Object Title -Like '*Auditing not configured*').Result | Should -Be 'Passed'
        }

        It 'Leaves the Graph response unchanged, because it is shared through the session cache' {
            $script:healthIssues[0].severity | Should -BeExactly 'high'
            $script:healthIssues[0].status | Should -BeExactly 'open'
            $script:healthIssues[0].ContainsKey('domainNamesString') | Should -BeFalse
            $script:healthIssues[0].PSObject.Properties['domainNamesString'] | Should -BeNullOrEmpty
        }
    }

    Context 'MT.1060 (drift folders)' {
        BeforeAll {
            $script:driftRoot = Join-Path $TestDrive 'drift'
            foreach ($folder in 'Policy A', 'ok') { $null = New-Item -ItemType Directory -Path (Join-Path $script:driftRoot $folder) -Force }
            '{"a":1,"b":2}' | Set-Content (Join-Path $script:driftRoot 'Policy A/baseline.json')
            '{"a":3}' | Set-Content (Join-Path $script:driftRoot 'Policy A/current.json')
            '{"a":1}' | Set-Content (Join-Path $script:driftRoot 'ok/baseline.json')
            '{"a":1}' | Set-Content (Join-Path $script:driftRoot 'ok/current.json')
            $script:savedDrift = $env:MAESTER_FOLDER_DRIFT
            $env:MAESTER_FOLDER_DRIFT = $script:driftRoot
            $script:rows = Invoke-Family 'MT.1060'
        }
        AfterAll { $env:MAESTER_FOLDER_DRIFT = $script:savedDrift }

        It 'Names instances MT.1060.folder.n with the folder name sanitised, and keeps the 2.x titles and instance tags' {
            $titles = @{ 1 = "Drift baseline in '{0}' is valid JSON"; 2 = "Drift current in '{0}' is valid JSON"; 3 = "Drift current in '{0}' has no missing properties"; 4 = "Drift all values in '{0}' match" }
            foreach ($folder in @(@{ Name = 'Policy A'; Safe = 'Policy_A' }, @{ Name = 'ok'; Safe = 'ok' })) {
                foreach ($n in 1..4) {
                    $row = $script:rows | Where-Object Id -EQ "MT.1060.$($folder.Safe).$n"
                    $row | Should -HaveCount 1 -Because "MT.1060.$($folder.Safe).$n"
                    # 2.x: "MT1060.<_.Name>.<n>: <title>" with the same title.
                    $row.Title | Should -BeExactly ($titles[$n] -f $folder.Name)
                    $row.ParentId | Should -Be 'MT.1060'
                    # A row carries the instance's own tags and nothing the engine adds: not the 2.x tag of the
                    # family (MT1060 selects it through the legacy tag table), not the test ID.
                    @($row.Tag | Sort-Object) | Should -Be @("MT1060.$n", "MT1060.$($folder.Name)", "MT1060.$($folder.Name).$n" | Sort-Object)
                }
            }
        }

        It 'Reports drift' {
            ($script:rows | Where-Object Id -EQ 'MT.1060.Policy_A.3').Result | Should -Be 'Failed'
            ($script:rows | Where-Object Id -EQ 'MT.1060.Policy_A.4').Result | Should -Be 'Failed'
            @($script:rows | Where-Object Id -Like 'MT.1060.ok.*' | Where-Object Result -NE 'Passed') | Should -HaveCount 0
        }
    }
}

Describe 'Parameters of a custom family source' {
    BeforeAll {
        $script:familyFile = Join-Path $TestDrive 'Test.CONTOSO.1234.ps1'
        @'
function Get-ContosoParameterInstance {
    [CmdletBinding()]
    param([int] $MaximumItems = 99, [string] $GitHubEnterprise = '')
    [pscustomobject]@{ Id = [string]$MaximumItems; Data = $GitHubEnterprise }
}
function Test-ContosoParameterInstance {
    [MaesterTest(Id = 'CONTOSO.1234', Title = 'Family parameters', Service = 'None', InstanceSource = 'Get-ContosoParameterInstance')]
    [CmdletBinding()]
    param(
        $Instance,
        # Maximum number of items.
        [int] $MaximumItems = 7,
        # A separate parameter the source does not declare.
        [bool] $Enabled = $true,
        # Enterprise setting.
        [MaesterParameter(Setting = 'GitHubEnterprise')]
        [string] $GitHubEnterprise = ''
    )
    return ($Enabled -and [int]$Instance.Id -eq $MaximumItems -and $Instance.Data -eq $GitHubEnterprise)
}
'@ | Set-Content -LiteralPath $script:familyFile
        "Family parameters.`n`n<!--- Results --->`n%TestResult%" | Set-Content -LiteralPath (Join-Path $TestDrive 'Test.CONTOSO.1234.md')
    }

    It 'Passes the test default to the source rather than its own default' {
        $rows = @(Invoke-MtTest -Path $script:familyFile -Config @{})
        $rows.Id | Should -Be 'CONTOSO.1234.7' -Because $rows[0].ReasonDetail
        $rows.Result | Should -Be 'Passed'
    }

    It 'Passes family overrides but leaves instance overrides until after expansion' {
        $config = @{ TestSettings = @(
                @{ Id = 'CONTOSO.1234'; Parameters = @{ MaximumItems = 4; Enabled = $true } }
                @{ Id = 'CONTOSO.1234.4'; Parameters = @{ MaximumItems = 5 } }
            ) }
        $rows = @(Invoke-MtTest -Path $script:familyFile -Config $config)
        $rows.Id | Should -Be 'CONTOSO.1234.4' -Because $rows[0].ReasonDetail
        $rows.Result | Should -Be 'Failed'
    }

    It 'Passes the actual sensitive value to the source while redacting the result' {
        $rows = @(Invoke-MtTest -Path $script:familyFile -Config @{ GlobalSettings = @{ GitHubEnterprise = 'example-enterprise' } })
        $rows.Result | Should -Be 'Passed'
        ($rows[0].Parameters | Where-Object Name -eq 'GitHubEnterprise').Value | Should -Be '[redacted]'
    }
}

Describe 'Emergency access family Graph replay' {
    BeforeAll {
        $script:fixtureRoot = Join-Path $PSScriptRoot '..\..\fixtures\graph-replay'
        Mock -ModuleName Maester Get-MtShippedMaesterConfig { [pscustomobject]@{} }
        Mock -ModuleName Maester Test-MtCaWIFBlockLegacyAuthentication { $true }
        Mock -ModuleName Maester Test-MtConditionalAccessWhatIf { }
    }

    AfterEach { $null = Disable-MtGraphFixture }

    It '<Id> expands with the <Source> account' -ForEach @(
        @{ Id = 'MT.1033'; Source = 'global'; Expected = 'second@contoso.com' }
        @{ Id = 'MT.1034'; Source = 'global'; Expected = 'first@contoso.com' }
        @{ Id = 'MT.1033'; Source = 'test override'; Expected = 'first@contoso.com' }
        @{ Id = 'MT.1034'; Source = 'test override'; Expected = 'second@contoso.com' }
    ) {
        $null = Enable-MtGraphFixture -Mode Replay -Path $script:fixtureRoot -Scenario 'issue-family-emergency-account-overrides'
        $config = @{
            GlobalSettings = @{ EmergencyAccessAccounts = @(@{ Id = 'fa4efa4e-0000-4000-8000-000000000001'; Type = 'User' }) }
        }
        if ($Source -eq 'test override') {
            $config.TestSettings = @(@{ Id = $Id; Parameters = @{ EmergencyAccessAccounts = @(@{ Id = 'fa4efa4e-0000-4000-8000-000000000002'; Type = 'User' }) } })
        }
        $rows = Invoke-Family $Id -Config $config
        $rows | Should -HaveCount 1
        $rows[0].Result | Should -Be 'Passed' -Because "$($rows[0].ReasonDetail); missing: $((Get-MtGraphFixtureStatus).Missing | ConvertTo-Json -Compress)"
        $rows[0].Title | Should -Match $Expected
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
    }
}

Describe 'Family instance sources that return nothing or fail' {
    BeforeAll {
        Mock -ModuleName Maester Get-MtShippedMaesterConfig { [pscustomobject]@{} }
        Mock -ModuleName Maester Invoke-MtGraphRequest { @{ value = @() } }
        Mock -ModuleName Maester Get-MtUser { }
    }

    It '<Id> gives one NoInstances row on the parent ID when the source is empty' -ForEach @(
        @{ Id = 'MT.1024' }, @{ Id = 'MT.1033' }, @{ Id = 'MT.1059' }, @{ Id = 'MT.1060' }
    ) {
        $saved = $env:MAESTER_FOLDER_DRIFT
        $env:MAESTER_FOLDER_DRIFT = $null
        try { $rows = Invoke-Family $Id } finally { $env:MAESTER_FOLDER_DRIFT = $saved }
        $rows | Should -HaveCount 1
        $rows[0].Id | Should -Be $Id
        $rows[0].Result | Should -Be 'Skipped'
        $rows[0].ReasonCode | Should -Be 'NoInstances'
    }

    It '<Id> gives one InstanceSourceFailed row on the parent ID when the source throws' -ForEach @(
        @{ Id = 'MT.1024' }, @{ Id = 'MT.1033' }, @{ Id = 'MT.1034' }, @{ Id = 'MT.1060' }
    ) {
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Graph is down' }
        Mock -ModuleName Maester Get-MtUser { throw 'Graph is down' }
        Mock -ModuleName Maester Get-MtEmergencyAccessUser { throw 'Graph is down' }
        $driftRoot = Join-Path $TestDrive 'failing-drift'
        $null = New-Item -ItemType Directory -Path (Join-Path $driftRoot 'one') -Force
        Mock -ModuleName Maester Get-ChildItem { throw 'Disk is down' } -ParameterFilter { $LiteralPath -eq $driftRoot }
        $saved = $env:MAESTER_FOLDER_DRIFT
        $env:MAESTER_FOLDER_DRIFT = $driftRoot
        # MT.1034 asks for the accounts only when some are configured.
        $override = if ($Id -eq 'MT.1034') { @{ EmergencyAccessAccounts = @(@{ Id = 'fa4efa4e-0000-4000-8000-000000000001'; Type = 'User' }) } } else { @{} }
        try { $rows = Invoke-Family $Id -Parameter $override } finally { $env:MAESTER_FOLDER_DRIFT = $saved }
        $rows | Should -HaveCount 1
        $rows[0].Id | Should -Be $Id
        $rows[0].Result | Should -Be 'Error'
        $rows[0].ReasonCode | Should -Be 'InstanceSourceFailed'
    }

    It 'MT.1059 is skipped, not an error, when Defender for Identity health issues cannot be read' {
        # 2.x showed no rows when Defender for Identity is not enabled; the run must not fail because of it.
        Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Resource not found' }
        $rows = Invoke-Family 'MT.1059'
        $rows | Should -HaveCount 1
        $rows[0].Id | Should -Be 'MT.1059'
        $rows[0].Result | Should -Be 'Skipped'
        $rows[0].ReasonCode | Should -Be 'TestSkipped'
        $rows[0].ReasonDetail | Should -BeLike '*Defender for Identity*'
        [Maester.Engine.MtSession]::GetCurrentTest() | Should -BeNullOrEmpty
    }
}
