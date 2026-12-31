BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:fixtures = Join-Path $PSScriptRoot '../fixtures/graph-replay'
}

Describe 'Conditional Access checks after policy plans become readable again' {
    BeforeEach {
        Push-Location $TestDrive
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
    }
    AfterEach {
        $null = Disable-MtGraphFixture
        InModuleScope Maester { $__MtSession.CaPlanReadWarning = $null }
        Pop-Location
    }

    It 'passes <Id> again in the same session' -ForEach @(
        @{ Id = 'MT.1323'; Scenario = 'ca-unregistered-covered' }
        @{ Id = 'MT.1324'; Scenario = 'cae-enabled' }
        @{ Id = 'MT.1326'; Scenario = 'cae-enabled' }
    ) {
        $denied = "$Scenario-$Id".Replace('.', '-').ToLowerInvariant()
        Copy-Item -LiteralPath "$script:fixtures/$Scenario" -Destination (Join-Path $TestDrive $denied) -Recurse
        $null = New-MtGraphFixture -Path $TestDrive -Scenario $denied -Uri 'beta/identity/conditionalAccess/plans' -StatusCode 403 -Response @{
            error = @{ code = 'Authorization_RequestDenied'; message = 'Access denied.' }
        }

        # The caller can read plans, loses access, then gets it back.
        $results = foreach ($step in @($script:fixtures, $Scenario), @($TestDrive, $denied), @($script:fixtures, $Scenario)) {
            $null = Enable-MtGraphFixture -Mode Replay -Path $step[0] -Scenario $step[1]
            (Invoke-MtTest -Id $Id -Config @{} -WarningAction SilentlyContinue).Result
            (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        }
        $results | Should -Be @('Passed', 'Investigate', 'Passed')
    }
}
