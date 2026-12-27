BeforeDiscovery {
    $fileId = 'fa4efa4e-0000-4000-8000-000000000001'
    $emailId = 'fa4efa4e-0000-4000-8000-000000000002'
    $immutableId = 'fa4efa4e-0000-4000-8000-000000000003'
    $file = @{ Name = 'Archive'; Guid = $fileId; ContentType = @('File', 'Email') }
    $original = $file + @{ DisplayName = 'Shared'; ImmutableId = $fileId }
    $renamed = $file + @{ DisplayName = 'Renamed'; ImmutableId = $fileId }
    $email = @{ Name = 'Shared'; DisplayName = 'Shared'; Guid = $emailId; ImmutableId = $emailId; ContentType = @('Email') }

    # Labels in different groups can share a display name. Only the email label has that technical name.
    $fileGroup = @{ ParentId = 'fa4efa4e-0000-4000-8000-000000000011' }
    $groupedEmail = $email + @{ ParentId = 'fa4efa4e-0000-4000-8000-000000000012' }
    $different = @(($file + $fileGroup + @{ DisplayName = 'First'; ImmutableId = $fileId }), $groupedEmail)
    $same = @(($original + $fileGroup), $groupedEmail)
    $ambiguous = @(($original + $fileGroup), $groupedEmail.Clone())
    $ambiguous[1].Name = 'Mail'
    $duplicateName = @(($original + $fileGroup), $groupedEmail.Clone())
    $duplicateName[1].Name = 'Archive'
    $sharedAlias = @(($file + @{ ImmutableId = $immutableId }), $email.Clone())
    $sharedAlias[1].ImmutableId = $immutableId

    function New-PolicyFixture {
        param([hashtable] $Properties = @{})
        $policy = @{
            Type = 'PublishedSensitivityLabel'
            Mode = 'Enforce'
            Enabled = $true
            Labels = @($fileId)
            ExchangeLocation = @('All')
            ExchangeLocationException = @()
            ModernGroupLocation = @()
            ModernGroupLocationException = @()
            PolicyRBACScopes = @()
        }
        foreach ($key in $Properties.Keys) { $policy[$key] = $Properties[$key] }
        [pscustomobject]$policy
    }

    $all = New-PolicyFixture
    $one = New-PolicyFixture @{ ExchangeLocation = @('UserA') }
    $emailOnly = New-PolicyFixture @{ Labels = @($emailId) }
    $byName = New-PolicyFixture @{ Labels = @('Shared'); ScopedLabels = @($emailId) }
    $noAudience = [pscustomobject]@{ Type = 'PublishedSensitivityLabel'; Mode = 'Enforce'; Enabled = $true; Labels = @($fileId) }
    $noEnabled = New-PolicyFixture
    $noEnabled.PSObject.Properties.Remove('Enabled')
    $allTarget = [pscustomobject]@{ Name = 'All'; DisplayName = 'All'; ImmutableIdentity = 'All' }
    $namedAll = [pscustomobject]@{ Name = 'Team'; DisplayName = 'All'; ImmutableIdentity = 'TeamA' }

    $script:cases = foreach ($case in @(
        @{ Id = 'A01'; Scenario = 'published file GUID'; Audience = 'All users' }
        @{ Id = 'A02'; Scenario = 'published email name'; Inventory = $different; Policies = @($byName); Expected = 'Failed' }
        @{ Id = 'A03'; Scenario = 'file renamed to the published email name'; Inventory = $same; Policies = @($byName); Expected = 'Failed' }
        @{ Id = 'A04'; Scenario = 'email GUID with duplicate display names'; Inventory = $same; Properties = @{ Labels = @($emailId); ScopedLabels = @($emailId) }; Expected = 'Failed' }
        @{ Id = 'A05'; Scenario = 'renamed file with name and scoped ID'; Inventory = @($renamed); Properties = @{ Labels = @('Archive'); ScopedLabels = @($fileId) }; Audience = 'All users' }
        @{ Id = 'A06'; Scenario = 'unique technical name alone'; Inventory = @($renamed); Properties = @{ Labels = @('Archive') }; Audience = 'All users' }
        @{ Id = 'A07'; Scenario = 'stale text with a valid scoped ID'; Inventory = @($renamed); Properties = @{ Labels = @('OldDisplayName'); ScopedLabels = @($fileId) }; Audience = 'All users' }
        @{ Id = 'A08'; Scenario = 'only a shared display name matches'; Inventory = $ambiguous; Properties = @{ Labels = @('Shared') }; Expected = 'Investigate' }
        @{ Id = 'A09'; Scenario = 'stable GUID after a rename'; Inventory = @($renamed); Audience = 'All users' }
        @{ Id = 'A10'; Scenario = 'immutable ID distinct from the GUID'; Inventory = @(($file + @{ DisplayName = 'Shared'; ImmutableId = $immutableId })); Properties = @{ Labels = @($immutableId) }; Audience = 'All users' }
        @{ Id = 'A11'; Scenario = 'scoped ID alone'; Inventory = @($renamed); Properties = @{ Labels = @(); ScopedLabels = @($fileId) }; Audience = 'All users' }
        @{ Id = 'A12'; Scenario = 'repeated records resolve both the same ID and name'; Inventory = @($original, $renamed); Properties = @{ Labels = @($fileId, 'Archive') }; Audience = 'All users' }
        @{ Id = 'A13'; Scenario = 'different canonical IDs share an immutable ID'; Inventory = $sharedAlias; Properties = @{ Labels = @($immutableId) }; Expected = 'Investigate' }

        @{ Id = 'P01'; Scenario = 'one user'; Policies = @($one); Audience = 'Selected users or groups' }
        @{ Id = 'P02'; Scenario = 'one Microsoft 365 group'; Properties = @{ ExchangeLocation = @(); ModernGroupLocation = @('GroupA') }; Audience = 'Selected users or groups' }
        @{ Id = 'P03'; Scenario = 'all except one user'; Properties = @{ ExchangeLocationException = @('UserA') }; Audience = 'Restricted' }
        @{ Id = 'P04'; Scenario = 'all within one administrative unit'; Properties = @{ PolicyRBACScopes = @('UnitA') }; Audience = 'Restricted' }
        @{ Id = 'P05'; Scenario = 'structured All target'; Properties = @{ ExchangeLocation = @($allTarget) }; Audience = 'All users' }
        @{ Id = 'P06'; Scenario = 'a target whose display name is All'; Properties = @{ ExchangeLocation = @($namedAll) }; Audience = 'Selected users or groups' }
        @{ Id = 'P07'; Scenario = 'empty audience'; Properties = @{ ExchangeLocation = @() }; Expected = 'Failed' }
        @{ Id = 'P08'; Scenario = 'audience properties unavailable'; Policies = @($noAudience); Expected = 'Investigate'; Audience = 'Unknown' }
        @{ Id = 'P09'; Scenario = 'only the email policy covers everyone'; Inventory = @($original, $email); Policies = @($one, $emailOnly); Audience = 'Selected users or groups' }
        @{ Id = 'P10'; Scenario = 'the same file label published twice'; Policies = @($one, $all); Audience = 'All users' }
        @{ Id = 'P11'; Scenario = 'all except one group'; Properties = @{ ModernGroupLocation = @('All'); ModernGroupLocationException = @('GroupA') }; Audience = 'Restricted' }

        @{ Id = 'C01'; Scenario = 'no policy'; Policies = @(); Expected = 'Failed' }
        @{ Id = 'C02'; Scenario = 'disabled policy'; Properties = @{ Enabled = $false }; Expected = 'Failed' }
        @{ Id = 'C03'; Scenario = 'test mode'; Properties = @{ Mode = 'TestWithoutNotifications' }; Expected = 'Failed' }
        @{ Id = 'C04'; Scenario = 'no file label'; Inventory = @($email); Policies = @($emailOnly); Expected = 'Failed' }
        @{ Id = 'C05'; Scenario = 'Enabled property omitted'; Policies = @($noEnabled); Audience = 'All users' }
        @{ Id = 'C06'; Scenario = 'policy access denied'; HttpStatus = 403; Expected = 'Skipped' }
        @{ Id = 'C07'; Scenario = 'policy service unavailable'; HttpStatus = 503; Expected = 'Error' }
        @{ Id = 'C08'; Scenario = 'policy with no labels'; Properties = @{ Labels = @() }; Expected = 'Failed' }

        @{ Id = 'X01'; Scenario = 'duplicate technical name across scopes'; Inventory = $duplicateName; Properties = @{ Labels = @('Archive') }; Expected = 'Investigate' }
        @{ Id = 'X02'; Scenario = 'all with unknown administrative scope'; Properties = @{ PolicyRBACScopes = $null }; Audience = 'Restrictions not verified' }
        @{ Id = 'X03'; Scenario = 'target with only a display name'; Properties = @{ ExchangeLocation = @([pscustomobject]@{ DisplayName = 'All' }) }; Expected = 'Investigate'; Audience = 'Unknown' }
    )) {
        @{
            Id = $case.Id
            Scenario = $case.Scenario
            Expected = $case.Expected ?? 'Passed'
            Audience = $case.Audience
            HttpStatus = $case.HttpStatus
            Labels = @(($case.Inventory ?? @($original)) | ForEach-Object { [pscustomobject]$_ })
            Policies = $case.Policies ?? @(New-PolicyFixture ($case.Properties ?? @{}))
        }
    }
}

BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue
    # Security & Compliance cmdlets are available only in a connected session.
    $script:stubLabel = -not (Get-Command Get-Label -ErrorAction SilentlyContinue)
    $script:stubPolicy = -not (Get-Command Get-LabelPolicy -ErrorAction SilentlyContinue)
    if ($script:stubLabel) { function global:Get-Label { [CmdletBinding()] param() } }
    if ($script:stubPolicy) { function global:Get-LabelPolicy { [CmdletBinding()] param() } }
}

AfterAll {
    if ($script:stubLabel) { Remove-Item -Path function:Get-Label }
    if ($script:stubPolicy) { Remove-Item -Path function:Get-LabelPolicy }
}

Describe 'MT.1173 sensitivity labels published for files' {
    It '<Id> <Scenario> returns <Expected>' -ForEach $script:cases {
        # The test reads through Get-MtExo, which caches for the session.
        Clear-MtExoCache
        Mock Test-MtConnection -ModuleName Maester { $Service -contains 'SecurityCompliance' -or $Service -contains 'EOP' }
        Mock Get-MgContext -ModuleName Maester { $null }
        Mock Get-Label -ModuleName Maester { $Labels }
        Mock Get-LabelPolicy -ModuleName Maester {
            if ($HttpStatus) {
                $exception = [Exception]::new('Policy request failed')
                $exception | Add-Member -NotePropertyName Response -NotePropertyValue ([pscustomobject]@{ StatusCode = $HttpStatus })
                throw $exception
            }
            $Policies
        }

        $row = Invoke-MtTest -Id MT.1173 -Config @{}
        $row.Result | Should -Be $Expected -Because ($row.ReasonDetail | Out-String)
        $detail = $row.ResultDetail.TestResult
        if ($Expected -in 'Passed', 'Failed') {
            $detail | Should -Match '\| Check \| Status \| Details \|'
            @($detail -split "`n" | Where-Object { $_.StartsWith('|') }) | Should -HaveCount 5
        }
        if ($Audience) { $detail | Should -Match $Audience }
        if ($Id -eq 'A12') { $detail | Should -Not -Match 'could not be verified' }
        if ($Audience -ne 'All users') { $detail | Should -Not -Match 'All users' }
        if ($Expected -eq 'Passed') {
            $detail.TrimStart() | Should -Match '^Well done\. At least one \[sensitivity label\]\([^)]+\) is published for files\.'
            $detail | Should -Match '\b1 published file-scoped label'
        }
        if ($Expected -eq 'Skipped') { $row.ResultDetail.TestSkipped | Should -Be 'NotAuthorized' }
        $detail | Should -Not -Match 'Copilot (honors|inherits|cannot honor)'
    }
}
