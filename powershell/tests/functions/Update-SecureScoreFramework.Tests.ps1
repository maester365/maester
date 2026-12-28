Describe 'Update-SecureScoreFramework -ChangesPath' {
    BeforeAll {
        $script:repoRoot = (Resolve-Path "$PSScriptRoot/../../..").Path
        $script:script = Join-Path $script:repoRoot 'build/secure-score/Update-SecureScoreFramework.ps1'

        function Invoke-Update {
            param([object] $Changes)
            $path = Join-Path $TestDrive 'changes.json'
            $Changes | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $path
            & $script:script -ChangesPath $path -SuitePath $script:suite -Date '2030-01-02' 6>$null
        }
        function Get-CatalogueLine { Get-Content -LiteralPath $script:catalogue | Where-Object { $_ -like '    {"Id"*' } | ForEach-Object { $_.TrimEnd(',') } }
    }

    BeforeEach {
        $script:suite = Join-Path $TestDrive ([guid]::NewGuid())
        Copy-Item -LiteralPath (Join-Path $script:repoRoot 'tests/secure-score') -Destination $script:suite -Recurse
        $script:catalogue = Join-Path $script:suite 'frameworks/secure-score.json'
        $script:before = Get-FileHash -LiteralPath $script:catalogue
        $script:linesBefore = @(Get-CatalogueLine)
    }

    It 'adds a new action in order and leaves every other line as it was' {
        Invoke-Update @{ new = @(@{ Id = 'aad_a_new_action'; Service = 'AzureAD'; Category = 'Identity'; Status = 'Current' }); retired = @() }

        $lines = @(Get-CatalogueLine)
        $added = '    {"Id": "aad_a_new_action", "Service": "AzureAD", "Category": "Identity", "Upstream": {"Status": "Current"}}'
        $lines[0] | Should -BeExactly $added
        @($lines | Where-Object { $_ -cne $added }) | Should -Be $script:linesBefore
        (Get-Content -LiteralPath (Join-Path $script:suite 'suite.json') -Raw) | Should -Match 'secureScoreControlProfiles, 2030-01-02'
    }

    It 'marks a retired action Deprecated and keeps it' {
        Invoke-Update @{ new = @(); retired = @(@{ Id = 'UserRiskPolicy'; Service = 'AzureAD'; Category = 'Identity'; Status = 'Deprecated' }) }

        $requirements = (Get-Content -LiteralPath $script:catalogue -Raw | ConvertFrom-Json).Requirements
        $requirements.Count | Should -Be $script:linesBefore.Count
        ($requirements | Where-Object Id -CEQ 'UserRiskPolicy').Upstream.Status | Should -BeExactly 'Deprecated'
    }

    It 'writes nothing when there are no changes' {
        Invoke-Update @{ new = @(); retired = @() }

        (Get-FileHash -LiteralPath $script:catalogue).Hash | Should -Be $script:before.Hash
    }

    It 'writes nothing when <Name>' -ForEach @(
        @{ Name = 'a new action is already listed'; Changes = @{ new = @(@{ Id = 'UserRiskPolicy'; Service = 'AzureAD'; Category = 'Identity'; Status = 'Current' }) }; Message = '*listed more than once*' }
        @{ Name = 'a retired action is not listed'; Changes = @{ retired = @(@{ Id = 'not_listed' }) }; Message = '*does not have these retired*not_listed*' }
        @{ Name = 'a retired action has no ID'; Changes = @{ retired = @(@{ Service = 'AzureAD' }) }; Message = '*retired improvement action has no Id*' }
        @{ Name = 'a new action has no service'; Changes = @{ new = @(@{ Id = 'aad_a_new_action'; Category = 'Identity'; Status = 'Current' }) }; Message = '*needs a Service*' }
    ) {
        { Invoke-Update $Changes } | Should -Throw $Message
        (Get-FileHash -LiteralPath $script:catalogue).Hash | Should -Be $script:before.Hash
    }
}
