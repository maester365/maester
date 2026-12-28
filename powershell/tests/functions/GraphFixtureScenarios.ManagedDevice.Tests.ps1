# Vary the two grant blocks in an isolated copy. The static scenarios cover OR with hybrid join and OR with strength.
BeforeDiscovery {
    $script:Cases = @(
        @{ Name = 'compliant-only'; Device = 'Passed'; Cis = 'Passed' }
        @{ Name = 'hybrid-only'; Hybrid = $true; Device = 'Passed'; Cis = 'Failed' }
        @{ Name = 'or-mfa'; Mfa = $true; Device = 'Failed'; Cis = 'Failed' }
        @{ Name = 'or-terms'; Extra = 'termsOfUse'; Device = 'Failed'; Cis = 'Failed' }
        @{ Name = 'or-custom'; Extra = 'customAuthenticationFactors'; Device = 'Failed'; Cis = 'Failed' }
        @{ Name = 'and-strength'; Strength = $true; RequireAll = $true; Device = 'Passed'; Cis = 'Failed' }
        @{ Name = 'and-terms'; Extra = 'termsOfUse'; RequireAll = $true; Device = 'Passed'; Cis = 'Failed' }
        @{ Name = 'and-custom'; Extra = 'customAuthenticationFactors'; RequireAll = $true; Device = 'Passed'; Cis = 'Failed' }
    )
}

BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:Source = Join-Path $PSScriptRoot '../fixtures/graph-replay/managed-device-or-strength'
    $script:Ids = 'MT.1014', 'MT.1188', 'CIS.M365.5.2.2.9', 'CIS.M365.5.2.2.10'
}

Describe 'Conditional Access grants for managed devices' {
    BeforeEach { Push-Location $TestDrive }
    AfterEach {
        $null = Disable-MtGraphFixture
        Pop-Location
    }

    It '<Name> gives <Device> for the Maester checks and <Cis> for the CIS checks' -ForEach $script:Cases {
        $copy = Join-Path $TestDrive $Name
        Copy-Item -LiteralPath $script:Source -Destination $copy -Recurse
        $fixture = @{ Path = $TestDrive; Scenario = $Name }
        $file = Get-ChildItem -Path "$copy/graph/get_beta_identity_conditionalaccess_policies_*.json"
        $data = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable
        foreach ($policy in $data.response.body.value) {
            $grant = $policy.grantControls
            if (-not $Strength) { $grant.authenticationStrength = $null }
            if ($Extra) { $grant[$Extra] = @('fa4efa4e-0000-4000-8000-000000101402') }
            if ($Hybrid) { $grant.builtInControls = @('domainJoinedDevice') }
            if ($Mfa) { $grant.builtInControls += 'mfa' }
            if ($RequireAll) { $grant.operator = 'AND' }
        }
        $null = New-MtGraphFixture @fixture -Uri $data.request.uri -Response $data.response.body
        $null = Enable-MtGraphFixture @fixture -Mode Replay
        $rows = @(Invoke-MtTest -Id $script:Ids -Config @{} -WarningAction SilentlyContinue)
        (Get-MtGraphFixtureStatus).MissingCount | Should -Be 0
        foreach ($id in $script:Ids) {
            $expected = if ($id -like 'MT.*') { $Device } else { $Cis }
            ($rows | Where-Object Id -eq $id).Result | Should -Be $expected -Because $id
        }
    }
}
