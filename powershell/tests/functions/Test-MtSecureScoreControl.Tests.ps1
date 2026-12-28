Describe 'Microsoft Secure Score improvement actions (MT.1264)' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        # The native-test functions are not exported; reach them the same way the agent tests do.
        Use-MtModuleFunction -Name Get-MtSecureScoreControlInstance
        Use-MtModuleFunction -Name Get-MtSecureScoreControlSeverity
        Use-MtModuleFunction -Name Get-MtSecureScoreControlProduct
        Use-MtModuleFunction -Name ConvertTo-MtSecureScoreInstanceId
        Use-MtModuleFunction -Name ConvertFrom-MtSecureScoreHtml
        Use-MtModuleFunction -Name Test-MtSecureScoreControl

        function Get-FakeControlProfile {
            param([string] $Id, [double] $MaxScore = 5, [string] $Service = 'MDO', [object[]] $StateUpdates = @(), [bool] $Deprecated = $false)
            [pscustomobject]@{
                id                  = $Id
                title               = "Title of $Id"
                maxScore            = $MaxScore
                service             = $Service
                controlCategory     = 'Apps'
                deprecated          = $Deprecated
                remediation         = "Fix $Id"
                remediationImpact   = 'Low'
                actionUrl           = "https://security.microsoft.com/$Id"
                controlStateUpdates = @($StateUpdates)
            }
        }
        function Get-FakeControlScore {
            param([string] $Name, [double] $Score)
            [pscustomobject]@{ controlName = $Name; score = $Score; description = "About $Name"; implementationStatus = 'Status text'; controlCategory = 'Apps' }
        }
    }

    BeforeEach {
        $script:TestResult = $null
        $script:Description = $null
        $script:SkippedBecause = $null
        $script:SkippedCustomReason = $null
        $script:Severity = $null

        Mock -ModuleName Maester Add-MtTestResultDetail {
            param($Result, $Description, $Severity, $SkippedBecause, $SkippedCustomReason)
            $script:TestResult = $Result
            $script:Description = $Description
            $script:Severity = $Severity
            $script:SkippedBecause = $SkippedBecause
            $script:SkippedCustomReason = $SkippedCustomReason
        }

        # Default tenant: three scored controls; the catalog also holds a control the tenant is not scored on.
        $script:Snapshot = [pscustomobject]@{
            value = @([pscustomobject]@{
                    controlScores = @(
                        (Get-FakeControlScore -Name 'mdo_safelinks' -Score 9),
                        (Get-FakeControlScore -Name 'AdminMFAV2' -Score 0.15),
                        (Get-FakeControlScore -Name 'exo_mailboxaudit' -Score 0)
                    )
                })
        }
        $script:Profiles = @(
            (Get-FakeControlProfile -Id 'mdo_safelinks' -MaxScore 9),
            (Get-FakeControlProfile -Id 'AdminMFAV2' -MaxScore 10 -Service 'AzureAD'),
            (Get-FakeControlProfile -Id 'exo_mailboxaudit' -MaxScore 3 -Service 'EXO'),
            (Get-FakeControlProfile -Id 'mda_okta_unscored' -MaxScore 5 -Service 'MDA_Okta')
        )
        $script:Recommendations = @{ value = @(@{ recommendationType = 'adminMFAV2' }) }

        Mock -ModuleName Maester Invoke-MtGraphRequest { $script:Snapshot } -ParameterFilter { $RelativeUri -eq 'security/secureScores' }
        Mock -ModuleName Maester Invoke-MtGraphRequest { $script:Profiles } -ParameterFilter { $RelativeUri -eq 'security/secureScoreControlProfiles' }
        Mock -ModuleName Maester Invoke-MtGraphRequest { $script:Recommendations } -ParameterFilter { $RelativeUri -like 'directory/recommendations*' }
    }

    AfterEach {
        # Result text must not contain backtick-wrapped code spans (repo result-text lint).
        if ($null -ne $script:TestResult) {
            $script:TestResult | Should -Not -Match '`[^`]+`'
        }
    }

    Context 'Instance source' {
        It 'returns one instance per scored control, not per catalog profile' {
            $instances = @(Get-MtSecureScoreControlInstance)

            $instances.Count | Should -Be 3
            $instances.Id | Should -Not -Contain 'mda_okta_unscored'
            ($instances | Where-Object Id -EQ 'mdo_safelinks').Title | Should -Be 'Title of mdo_safelinks.'
        }

        It 'reads only the latest snapshot, without paging through the history' {
            $null = @(Get-MtSecureScoreControlInstance)

            Should -Invoke Invoke-MtGraphRequest -ModuleName Maester -Exactly -Times 1 -ParameterFilter {
                $RelativeUri -eq 'security/secureScores' -and $DisablePaging -and $QueryParameters['$top'] -eq 1
            }
        }

        It 'sets the severity from the maximum points' {
            $instances = @(Get-MtSecureScoreControlInstance)

            ($instances | Where-Object Id -EQ 'AdminMFAV2').Severity | Should -Be 'High'
            ($instances | Where-Object Id -EQ 'mdo_safelinks').Severity | Should -Be 'High'
            ($instances | Where-Object Id -EQ 'exo_mailboxaudit').Severity | Should -Be 'Low'
        }

        It 'tags each instance with the control service and category' {
            $instance = @(Get-MtSecureScoreControlInstance) | Where-Object Id -EQ 'AdminMFAV2'

            $instance.Tag | Should -Contain 'AzureAD'
            $instance.Tag | Should -Contain 'Apps'
        }

        It 'names the action in Fields as the framework spells it (the profile id), with its points, for the report' {
            # The snapshot's control name and the profile id differ in case here: the profile join ignores case,
            # the instance ID keeps the control name, and the report needs the profile id that secure-score.json uses.
            $script:Snapshot.value[0].controlScores = @(Get-FakeControlScore -Name 'adminMFAV2' -Score 0.15)
            $script:Profiles = @(Get-FakeControlProfile -Id 'AdminMFAV2' -MaxScore 10 -Service 'AzureAD')

            $instance = @(Get-MtSecureScoreControlInstance)[0]

            $instance.Id | Should -BeExactly 'adminMFAV2'
            $instance.Fields.SecureScoreAction | Should -BeExactly 'AdminMFAV2'
            $instance.Fields.SecureScorePoints | Should -BeExactly '0.15 of 10'
        }

        It 'writes the points the same way in any culture' {
            $culture = [cultureinfo]::CurrentCulture
            try {
                [cultureinfo]::CurrentCulture = 'de-DE'
                $instance = @(Get-MtSecureScoreControlInstance) | Where-Object Id -EQ 'AdminMFAV2'
            } finally { [cultureinfo]::CurrentCulture = $culture }

            $instance.Fields.SecureScorePoints | Should -BeExactly '0.15 of 10'
        }

        It 'places each instance under the product its service is about' {
            $instances = @(Get-MtSecureScoreControlInstance)

            ($instances | Where-Object Id -EQ 'AdminMFAV2').Product | Should -Be 'entra'
            ($instances | Where-Object Id -EQ 'exo_mailboxaudit').Product | Should -Be 'exchange'
            # Defender for Office keeps the family's Defender product and Exposure Management feature.
            ($instances | Where-Object Id -EQ 'mdo_safelinks').Product | Should -BeNullOrEmpty
            ($instances | Where-Object Id -EQ 'mdo_safelinks').Feature | Should -BeNullOrEmpty
        }

        It 'marks a control that is also an Entra recommendation, matching the name without regard to case' {
            $instances = @(Get-MtSecureScoreControlInstance)

            ($instances | Where-Object Id -EQ 'AdminMFAV2').Data.InMt1024 | Should -BeTrue
            ($instances | Where-Object Id -EQ 'exo_mailboxaudit').Data.InMt1024 | Should -BeFalse
        }

        It 'does not mark an AzureAD control that is not an Entra recommendation' {
            $script:Snapshot.value[0].controlScores = @(Get-FakeControlScore -Name 'AATP_AccountWithLeakedCredentials' -Score 5)
            $script:Profiles = @(Get-FakeControlProfile -Id 'AATP_AccountWithLeakedCredentials' -Service 'AzureAD')

            $instance = @(Get-MtSecureScoreControlInstance)[0]

            $instance.Data.InMt1024 | Should -BeFalse
        }

        It 'still returns instances when the Entra recommendations cannot be read' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Forbidden' } -ParameterFilter { $RelativeUri -like 'directory/recommendations*' }

            $instances = @(Get-MtSecureScoreControlInstance)

            $instances.Count | Should -Be 3
            $instances.Data.InMt1024 | Should -Not -Contain $true
        }

        It 'turns a control name that is not a valid instance ID into one, so the family still runs' {
            $script:Snapshot.value[0].controlScores = @(
                (Get-FakeControlScore -Name 'mdo_safelinks' -Score 9),
                (Get-FakeControlScore -Name '_Turn on audit (EXO)' -Score 0)
            )
            $script:Profiles = @((Get-FakeControlProfile -Id 'mdo_safelinks' -MaxScore 9), (Get-FakeControlProfile -Id '_Turn on audit (EXO)' -MaxScore 3))

            $instances = @(Get-MtSecureScoreControlInstance)

            $instances.Id | Should -Be @('mdo_safelinks', 'Turn-on-audit--EXO-')
            foreach ($id in $instances.Id) { $id | Should -Match '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z' }
            ($instances | Where-Object Id -EQ 'Turn-on-audit--EXO-').Title | Should -Be 'Title of _Turn on audit (EXO).'
        }

        It 'keeps instance IDs unique when two control names map to the same ID' {
            $script:Snapshot.value[0].controlScores = @((Get-FakeControlScore -Name 'a b' -Score 0), (Get-FakeControlScore -Name 'a-b' -Score 0), (Get-FakeControlScore -Name 'A_B' -Score 0))
            $script:Profiles = @((Get-FakeControlProfile -Id 'a b'), (Get-FakeControlProfile -Id 'a-b'), (Get-FakeControlProfile -Id 'A_B'))

            $instances = @(Get-MtSecureScoreControlInstance)

            $instances.Id | Should -Be @('a-b', 'a-b-2', 'A_B')
        }

        It 'cuts a long control name to the 128 characters an instance ID allows' {
            $long = 'x' * 200
            $script:Snapshot.value[0].controlScores = @((Get-FakeControlScore -Name $long -Score 0), (Get-FakeControlScore -Name ($long + 'y') -Score 0))
            $script:Profiles = @((Get-FakeControlProfile -Id $long), (Get-FakeControlProfile -Id ($long + 'y')))

            $instances = @(Get-MtSecureScoreControlInstance)

            $instances[0].Id.Length | Should -Be 128
            $instances[1].Id | Should -Be (('x' * 126) + '-2')
        }

        It 'skips a control whose name has no letter or digit' {
            $script:Snapshot.value[0].controlScores = @((Get-FakeControlScore -Name 'mdo_safelinks' -Score 9), (Get-FakeControlScore -Name ' -- ' -Score 0))

            $instances = @(Get-MtSecureScoreControlInstance)

            $instances.Id | Should -Be @('mdo_safelinks')
        }

        It 'runs the whole family when a control name is not a valid instance ID' {
            $script:Snapshot.value[0].controlScores = @((Get-FakeControlScore -Name 'mdo_safelinks' -Score 9), (Get-FakeControlScore -Name 'Turn on audit' -Score 0))
            $script:Profiles = @((Get-FakeControlProfile -Id 'mdo_safelinks' -MaxScore 9), (Get-FakeControlProfile -Id 'Turn on audit' -MaxScore 3))

            # Offline run: Graph forced connected through the run config, licences Unknown (never a skip).
            Mock -ModuleName Maester Get-MtShippedMaesterConfig { [pscustomobject]@{} }
            $runConfig = [pscustomobject]@{ Environment = [pscustomobject]@{ Services = [pscustomobject]@{ Graph = $true } } }
            Push-Location $TestDrive
            try { $rows = @(Invoke-MtTest -Id 'MT.1264' -Config $runConfig 3>$null 6>$null) } finally { Pop-Location }

            $rows.ReasonCode | Should -Not -Contain 'InvalidInstanceId'
            $rows.Id | Should -Contain 'MT.1264.Turn-on-audit'
        }

        It 'writes the action and its points to the Fields of each result row' {
            # Offline run, as above: the engine turns the instance's Fields into the row's Fields.
            Mock -ModuleName Maester Get-MtShippedMaesterConfig { [pscustomobject]@{} }
            $runConfig = [pscustomobject]@{ Environment = [pscustomobject]@{ Services = [pscustomobject]@{ Graph = $true } } }
            Push-Location $TestDrive
            try { $rows = @(Invoke-MtTest -Id 'MT.1264' -Config $runConfig 3>$null 6>$null) } finally { Pop-Location }

            $row = $rows | Where-Object Id -EQ 'MT.1264.exo_mailboxaudit'
            $row.Fields.SecureScoreAction | Should -BeExactly 'exo_mailboxaudit'
            $row.Fields.SecureScorePoints | Should -BeExactly '0 of 3'
        }

        It 'keeps a scored control that has no profile so the test reports it as an error' {
            $script:Profiles = @($script:Profiles | Where-Object id -NE 'exo_mailboxaudit')

            $instances = @(Get-MtSecureScoreControlInstance)

            $instances.Count | Should -Be 3
            $missing = $instances | Where-Object Id -EQ 'exo_mailboxaudit'
            $missing.Data.Profile | Should -BeNullOrEmpty
            # No profile, no ID the framework knows and no maximum: nothing for the report to match or show.
            $missing.PSObject.Properties['Fields'] | Should -BeNullOrEmpty
            { Test-MtSecureScoreControl -Instance $missing } | Should -Throw '*no control profile*'
        }

        It 'skips a control whose portal state update reaches the test through instance creation' {
            $script:Profiles = @(Get-FakeControlProfile -Id 'exo_mailboxaudit' -MaxScore 5 -StateUpdates @([pscustomobject]@{ state = 'Ignored'; updatedBy = 'admin@contoso.com'; comment = 'Handled elsewhere'; updatedDateTime = '2026-10-01T00:00:00Z' }))
            $script:Snapshot.value[0].controlScores = @(Get-FakeControlScore -Name 'exo_mailboxaudit' -Score 0)

            $instance = @(Get-MtSecureScoreControlInstance) | Where-Object Id -EQ 'exo_mailboxaudit'

            Test-MtSecureScoreControl -Instance $instance | Should -BeNullOrEmpty
        }

        It 'skips a deprecated control' {
            $script:Profiles = @($script:Profiles | Where-Object id -NE 'exo_mailboxaudit') + @(Get-FakeControlProfile -Id 'exo_mailboxaudit' -MaxScore 3 -Deprecated $true)

            @(Get-MtSecureScoreControlInstance).Id | Should -Not -Contain 'exo_mailboxaudit'
        }

        It 'carries the snapshot date on every instance' {
            $script:Snapshot.value[0] | Add-Member -NotePropertyName createdDateTime -NotePropertyValue '2026-11-12T03:00:00Z'

            $instances = @(Get-MtSecureScoreControlInstance)
            $instances.Count | Should -Be 3
            $instances | ForEach-Object { $_.Data.SnapshotDate | Should -Be '2026-11-12T03:00:00Z' }
        }

        It 'returns no instances when the tenant has no snapshot yet' {
            $script:Snapshot = [pscustomobject]@{ value = @() }

            @(Get-MtSecureScoreControlInstance).Count | Should -Be 0
        }

        It 'skips the family as NotAuthorized on a 403 from Graph' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw '403 Forbidden: Authorization_RequestDenied' } -ParameterFilter { $RelativeUri -eq 'security/secureScores' }

            @(Get-MtSecureScoreControlInstance).Count | Should -Be 0
            $script:SkippedBecause | Should -Be 'NotAuthorized'
        }

        It 'lets an unexpected failure throw so the engine records it as Error' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Service unavailable' } -ParameterFilter { $RelativeUri -eq 'security/secureScores' }

            { Get-MtSecureScoreControlInstance } | Should -Throw '*Service unavailable*'
        }

        It 'lets a failure that only mentions authorization throw, because it is not a 403' {
            Mock -ModuleName Maester Invoke-MtGraphRequest { throw 'Authorization service unavailable' } -ParameterFilter { $RelativeUri -eq 'security/secureScores' }

            { Get-MtSecureScoreControlInstance } | Should -Throw '*Authorization service unavailable*'
            $script:SkippedBecause | Should -BeNullOrEmpty
        }
    }

    Context 'Severity' {
        It 'maps <MaxScore> points to <Expected>' -ForEach @(
            @{ MaxScore = 10; Expected = 'High' }
            @{ MaxScore = 8; Expected = 'High' }
            @{ MaxScore = 7; Expected = 'Medium' }
            @{ MaxScore = 4; Expected = 'Medium' }
            @{ MaxScore = 3; Expected = 'Low' }
            @{ MaxScore = 1; Expected = 'Low' }
        ) {
            Get-MtSecureScoreControlSeverity -MaxScore $MaxScore | Should -Be $Expected
        }
    }

    Context 'Product' {
        It 'maps the <Service> service to <Product> <Feature>' -ForEach @(
            @{ Service = 'AzureAD'; Product = 'entra'; Feature = $null }
            @{ Service = 'EXO'; Product = 'exchange'; Feature = $null }
            @{ Service = 'MS Teams'; Product = 'teams'; Feature = $null }
            @{ Service = 'SPO'; Product = 'sharepoint'; Feature = $null }
            @{ Service = 'MIP'; Product = 'purview'; Feature = $null }
            @{ Service = 'Admincenter'; Product = 'microsoft-365'; Feature = $null }
            @{ Service = 'Azure ATP'; Product = 'defender'; Feature = 'defender-for-identity' }
            @{ Service = 'MDO'; Product = $null; Feature = $null }
            @{ Service = 'MDA_Okta'; Product = $null; Feature = $null }
            @{ Service = ''; Product = $null; Feature = $null }
        ) {
            $placement = Get-MtSecureScoreControlProduct -Service $Service
            $placement.Product | Should -Be $Product
            $placement.Feature | Should -Be $Feature
        }

        It 'uses only product and feature keys that are in the Maester taxonomy' {
            $taxonomy = Import-PowerShellDataFile "$PSScriptRoot/../../assets/MaesterTaxonomy.psd1"
            foreach ($service in 'AzureAD', 'EXO', 'MS Teams', 'SPO', 'MIP', 'FORMS', 'SWAY', 'Admincenter', 'Azure ATP') {
                $placement = Get-MtSecureScoreControlProduct -Service $service
                ($taxonomy | ConvertTo-Json -Depth 10) | Should -Match ([regex]::Escape("`"$($placement.Product)`""))
                if ($placement.Feature) {
                    ($taxonomy | ConvertTo-Json -Depth 10) | Should -Match ([regex]::Escape("`"$($placement.Feature)`""))
                }
            }
        }
    }

    Context 'HTML conversion' {
        It 'turns links, list items and line breaks into markdown and drops other tags' {
            $html = '<p>Turn it on.<br/>Then <a href="https://contoso.com/x">check it</a>.</p><ul><li>One&nbsp;</li><li>Two</li></ul>'

            $md = ConvertFrom-MtSecureScoreHtml -Html $html

            $md | Should -Match '\[check it\]\(https://contoso.com/x\)'
            $md | Should -Match '(?m)^- One$'
            $md | Should -Match '(?m)^- Two$'
            $md | Should -Not -Match '<[^>]+>'
            $md | Should -Not -Match '&nbsp;'
        }

        It 'does not turn encoded markup back into HTML' -ForEach @(
            @{ Html = '&lt;script&gt;alert(1)&lt;/script&gt;'; Expected = '\<script\>alert(1)\</script\>' }
            @{ Html = '&lt;img src=x onerror=alert(1)&gt;'; Expected = '\<img src=x onerror=alert(1)\>' }
            @{ Html = '<p>&lt;iframe src="https://example.com"&gt;&lt;/iframe&gt;</p>'; Expected = '\<iframe src="https://example.com"\>\</iframe\>' }
        ) {
            ConvertFrom-MtSecureScoreHtml -Html $Html | Should -BeExactly $Expected
        }

        It 'keeps an encoded placeholder as text instead of dropping it' {
            ConvertFrom-MtSecureScoreHtml -Html '<p>Run Set-Mailbox -Identity &lt;MailboxIdentity&gt; -AuditEnabled $true</p>' |
                Should -BeExactly 'Run Set-Mailbox -Identity \<MailboxIdentity\> -AuditEnabled $true'
        }

        It 'returns an empty string for empty input' {
            ConvertFrom-MtSecureScoreHtml -Html '' | Should -Be ''
            ConvertFrom-MtSecureScoreHtml -Html $null | Should -Be ''
        }
    }

    Context 'Test' {
        BeforeEach {
            function Get-FakeInstance {
                param([double] $Score, [double] $MaxScore, [object[]] $StateUpdates = @(), [bool] $InMt1024 = $false, [object] $SnapshotDate = $null)
                [pscustomobject]@{
                    Id       = 'ctrl'
                    Severity = 'Medium'
                    Data     = [pscustomobject]@{
                        ControlScore = (Get-FakeControlScore -Name 'ctrl' -Score $Score)
                        Profile      = (Get-FakeControlProfile -Id 'ctrl' -MaxScore $MaxScore -StateUpdates $StateUpdates)
                        InMt1024     = $InMt1024
                        SnapshotDate = $SnapshotDate
                    }
                }
            }
        }

        It 'passes when the control has all of its points' {
            Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 9 -MaxScore 9) | Should -BeTrue
            $script:TestResult | Should -Match '9 of 9 points'
            $script:TestResult | Should -Not -Match 'Open this improvement action'
            $script:Severity | Should -Be 'Medium'
        }

        It 'fails with the points earned and a link when the control has fewer points' {
            Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 0.15 -MaxScore 10) | Should -BeFalse
            $script:TestResult | Should -Match '0.15 of 10 points'
            $script:TestResult | Should -Match 'Open this improvement action\]\(https://security.microsoft.com/ctrl\)'
        }

        It 'shows the snapshot date in UTC when Graph returns it as text' {
            Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 9 -MaxScore 9 -SnapshotDate '2026-11-12T03:00:00Z') | Should -BeTrue
            $script:TestResult | Should -Match 'snapshot taken 2026-11-12 03:00 UTC'
        }

        It 'shows the snapshot date in UTC when Graph returns it as a date' {
            $date = [datetime]::SpecifyKind([datetime]'2026-11-12T03:00:00', [System.DateTimeKind]::Utc)
            Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 0 -MaxScore 3 -SnapshotDate $date) | Should -BeFalse
            $script:TestResult | Should -Match 'snapshot taken 2026-11-12 03:00 UTC'
        }

        It 'says the snapshot date could not be read instead of failing' {
            Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 9 -MaxScore 9 -SnapshotDate 'not a date') | Should -BeTrue
            $script:TestResult | Should -Match 'date of the Secure Score snapshot could not be read'
        }

        It 'leaves the snapshot line out when the snapshot has no date' {
            Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 9 -MaxScore 9) | Should -BeTrue
            $script:TestResult | Should -Not -Match 'snapshot taken'
        }

        It 'skips a control marked <State> and reports who set it and their comment' -ForEach @(
            @{ State = 'Ignored'; Label = 'risk accepted' }
            @{ State = 'ThirdParty'; Label = 'resolved through third party' }
            @{ State = 'AlternateMitigation'; Label = 'resolved through alternate mitigation' }
            @{ State = 'Reviewed'; Label = 'reviewed' }
        ) {
            $update = [pscustomobject]@{ state = $State; updatedBy = 'admin@contoso.com'; comment = 'Handled elsewhere'; updatedDateTime = '2026-10-01T00:00:00Z' }

            Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 0 -MaxScore 5 -StateUpdates @($update)) | Should -BeNullOrEmpty
            $script:SkippedBecause | Should -Be 'Custom'
            $script:SkippedCustomReason | Should -Match $Label
            # updatedBy is tenant data, so it goes through Get-MtSafeMarkdown; the @ comes back escaped.
            $script:SkippedCustomReason | Should -Match 'admin\\@contoso\.com'
            $script:SkippedCustomReason | Should -Match 'Handled elsewhere'
        }

        It 'does not skip a Planned control, since the work is not done yet' {
            $update = [pscustomobject]@{ state = 'Planned'; updatedBy = 'admin@contoso.com'; comment = $null; updatedDateTime = '2026-10-01T00:00:00Z' }

            Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 0 -MaxScore 5 -StateUpdates @($update)) | Should -BeFalse
            $script:SkippedBecause | Should -BeNullOrEmpty
        }

        It 'does not skip a control left in the Default state' {
            $update = [pscustomobject]@{ state = 'Default'; updatedBy = $null; comment = $null; updatedDateTime = $null }

            Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 0 -MaxScore 5 -StateUpdates @($update)) | Should -BeFalse
            $script:SkippedBecause | Should -BeNullOrEmpty
        }

        It 'uses the latest state when the control was set back to Default after being ignored' {
            $updates = @(
                [pscustomobject]@{ state = 'Ignored'; updatedBy = 'admin@contoso.com'; comment = $null; updatedDateTime = '2026-09-01T00:00:00Z' },
                [pscustomobject]@{ state = 'Default'; updatedBy = 'admin@contoso.com'; comment = $null; updatedDateTime = '2026-10-01T00:00:00Z' }
            )

            Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 0 -MaxScore 5 -StateUpdates $updates) | Should -BeFalse
            $script:SkippedBecause | Should -BeNullOrEmpty
        }

        It 'notes the overlap with MT.1024 only for controls that are Entra recommendations' {
            $null = Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 0 -MaxScore 5 -InMt1024 $true)
            $script:Description | Should -Match 'MT.1024'

            $null = Test-MtSecureScoreControl -Instance (Get-FakeInstance -Score 0 -MaxScore 5 -InMt1024 $false)
            $script:Description | Should -Not -Match 'MT.1024'
        }
    }
}
