Describe 'Invoke-Maester' {
    It 'requests preview scopes when the selected tags can run preview tests: <Case>' -TestCases @(
        @{ Case = 'Preview switch'; Parameters = @{ IncludePreview = $true }; Expected = $true }
        @{ Case = 'specific tag'; Parameters = @{ Tag = 'Entra' }; Expected = $true }
        @{ Case = 'default selection'; Parameters = @{}; Expected = $false }
        @{
            Case = 'explicit exclusion'; Parameters = @{ Tag = 'Entra'; ExcludeTag = 'Preview' }
            Expected = $false
        }
    ) {
        param ($Parameters, $Expected)

        Mock -ModuleName Maester Test-MtContext { throw 'Context selection captured.' }

        $ExpectedIncludePreview = $Expected
        $Parameters.DisableTelemetry = $true
        $Parameters.NoLogo = $true
        $Parameters.NonInteractive = $true

        { Invoke-Maester @Parameters } | Should -Throw 'Context selection captured.'
        Should -Invoke -ModuleName Maester Test-MtContext -Times 1 -Exactly -ParameterFilter {
            [bool]$IncludePreview -eq $ExpectedIncludePreview
        }
    }

    It 'Stops with the replacement when the removed <_> tag is used' -ForEach @('All', 'Full') {
        Mock -ModuleName Maester Test-MtContext { throw 'Tests should not start.' }

        { Invoke-Maester -Tag $_ -DisableTelemetry -NoLogo -NonInteractive } | Should -Throw "*'$_' tag was removed in Maester 3.0*"
        { Invoke-Maester -ExcludeTag $_ -DisableTelemetry -NoLogo -NonInteractive } | Should -Throw '*removed in Maester 3.0*'
        Should -Invoke -ModuleName Maester Test-MtContext -Times 0 -Exactly
    }

    It 'Rejects a MailTestResultsUri that is not an absolute HTTP(S) URI before running tests: <_>' -ForEach @(
        'maester.contoso.com/report.html', 'javascript:alert(1)', 'file:///tmp/report.html'
    ) {
        Mock -ModuleName Maester Test-MtContext { throw 'Tests should not start.' }

        { Invoke-Maester -MailTestResultsUri $_ -DisableTelemetry -NoLogo -NonInteractive } | Should -Throw '*absolute HTTP or HTTPS*'
        Should -Invoke -ModuleName Maester Test-MtContext -Times 0 -Exactly
    }

    It 'Not connected to graph should return error' {
        if (Get-MgContext) { Disconnect-Graph } # Ensure we are disconnected
        { Invoke-Maester } | Should -Throw 'Not connected to Microsoft Graph.*'
    }

    It 'Validates smoke test results' {
        if (Get-MgContext) { Disconnect-Graph } # Ensure we are disconnected

        $maesterParams = @{
            Path                 = [System.IO.Path]::GetFullPath((Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath "smoketests"))
            OutputFolder         = [System.IO.Path]::GetFullPath((Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath "test-results"))
            PassThru             = $true
            SkipGraphConnect     = $true
            NonInteractive       = $true
            OutputFolderFileName = "TestResults"
            ExcludeTag           = "testtag"
            NoLogo               = $true
            SkipBuiltIn          = $true
        }
        $Result = Invoke-Maester @maesterParams
        # Dynamically calculate expected counts from smoke test files
        $smokeTestFiles = Get-ChildItem -Path $maesterParams.Path -Filter *.ps1 -Recurse
        $expectedTotalCount = 0
        $expectedPassedCount = 0
        $expectedFailedCount = 0
        $expectedSkippedCount = 0
        $expectedErrorCount = 0
        $expectedNotRunCount = 0
        foreach ($file in $smokeTestFiles) {
            $content = Get-Content -Path $file.FullName
            foreach ($line in $content) {
                if ($line -match 'It.*Smoke_Success') {
                    $expectedPassedCount++; $expectedTotalCount++
                } elseif ($line -match 'It.*Smoke_Failed') {
                    $expectedFailedCount++; $expectedTotalCount++
                } elseif ($line -match 'It.*Smoke_Error') {
                    $expectedErrorCount++; $expectedTotalCount++
                } elseif ($line -match 'It.*Smoke_Skipped') {
                    $expectedSkippedCount++; $expectedTotalCount++
                } elseif ($line -match 'It.*Smoke_NotRun') {
                    $expectedNotRunCount++; $expectedTotalCount++
                }
            }
        }

        # Validate the test results structure
        $Result | Should -Not -BeNullOrEmpty -Because 'there should be a result'
        $Result.TotalCount | Should -BeExactly $expectedTotalCount -Because 'counting Total'
        $Result.FailedCount | Should -BeExactly $expectedFailedCount -Because 'counting Failed'
        $Result.ErrorCount | Should -BeExactly $expectedErrorCount -Because 'counting Error'
        $Result.PassedCount | Should -BeExactly $expectedPassedCount -Because 'counting Success'
        $Result.SkippedCount | Should -BeExactly $expectedSkippedCount -Because 'counting Skipped'
        $Result.NotRunCount | Should -BeExactly $expectedNotRunCount -Because 'counting Notrun'
    }

    It 'Generates a markdown summary file with counters table' {
        if (Get-MgContext) { Disconnect-Graph } # Ensure we are disconnected

        $outputRoot = Join-Path -Path $PSScriptRoot -ChildPath '../test-results'
        $summaryPath = Join-Path -Path ([System.IO.Path]::GetFullPath($outputRoot)) -ChildPath 'TestResults-summary.md'

        if (Test-Path $summaryPath) {
            Remove-Item -Path $summaryPath -Force
        }

        $maesterParams = @{
            Path                      = [System.IO.Path]::GetFullPath((Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'smoketests'))
            OutputFolder              = [System.IO.Path]::GetFullPath($outputRoot)
            PassThru                  = $true
            SkipGraphConnect          = $true
            NonInteractive            = $true
            OutputFolderFileName      = 'TestResults'
            ExcludeTag                = 'testtag'
            NoLogo                    = $true
            OutputMarkdownSummaryFile = $summaryPath
            # The smoke tests are enough for the summary; the built-in tests would all be skipped, slowly.
            SkipBuiltIn               = $true
        }

        $result = Invoke-Maester @maesterParams
        $result | Should -Not -BeNullOrEmpty -Because 'there should be a result'

        Test-Path $summaryPath | Should -BeTrue -Because 'the markdown summary file should be created'

        $summaryContent = Get-Content -Path $summaryPath -Raw
        $summaryContent | Should -BeLike '*| Metric | Count |*'
        $summaryContent | Should -Match '\|\s*Passed\b[^|]*\|'
        $summaryContent | Should -Match '\|\s*Failed\b[^|]*\|'
        $summaryContent | Should -Match '\|\s*Total\b[^|]*\|'
    }

    It 'Warns instead of failing when the HTML report cannot be opened' {
        if (Get-MgContext) { Disconnect-Graph } # Ensure we are disconnected

        $outputRoot = Join-Path -Path $TestDrive -ChildPath 'open-report'
        # A headless Linux agent without xdg-open: Invoke-Item throws a Win32Exception there.
        Mock -ModuleName Maester Get-MtUserInteractive { $true }
        Mock -ModuleName Maester Invoke-Item { throw 'An error occurred trying to start process' }

        $maesterParams = @{
            Path                 = [System.IO.Path]::GetFullPath((Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'smoketests'))
            OutputFolder         = $outputRoot
            PassThru             = $true
            SkipGraphConnect     = $true
            OutputFolderFileName = 'TestResults'
            ExcludeTag           = 'testtag'
            NoLogo               = $true
            DisableTelemetry     = $true
            SkipBuiltIn          = $true
        }

        $result = Invoke-Maester @maesterParams -ErrorAction Stop -WarningVariable openWarnings -WarningAction SilentlyContinue

        $result | Should -Not -BeNullOrEmpty -Because 'the run itself succeeded'
        Test-Path (Join-Path $outputRoot 'TestResults.html') | Should -BeTrue -Because 'the report was written before the open failed'
        Should -Invoke -ModuleName Maester Invoke-Item -Times 1 -Exactly
        "$openWarnings" | Should -BeLike '*Could not open the report*'
    }

    Context 'Affected objects and PII redaction' {
        BeforeAll {
            if (Get-MgContext) { Disconnect-Graph }

            $script:piiTestsPath = Join-Path $TestDrive 'piitests/Custom'
            $null = New-Item -Path $script:piiTestsPath -ItemType Directory -Force
            Set-Content -Path (Join-Path $script:piiTestsPath 'Pii.Tests.ps1') -Value @'
Describe 'PiiSample' -Tag 'PiiSample' {
    It 'MT.9999: Pii sample' {
        $user = [PSCustomObject]@{
            id                = '9a9a9a9a-1111-2222-3333-444444444444'
            displayName       = 'Jane Doe'
            userPrincipalName = 'jane.doe@contoso.com'
        }
        Add-MtTestResultDetail -Description 'd' -Result "Checked jane.doe@contoso.com`n%TestResult%" -GraphObjects $user -GraphObjectType Users
        $true | Should -BeTrue
    }
}
'@
            # Mirrors MT.1033: Get-MtUser caches a list read during discovery and the UPN lands in the test title.
            Set-Content -Path (Join-Path $script:piiTestsPath 'PiiTitle.Tests.ps1') -Value @'
BeforeDiscovery {
    $MemberUsers = & (Get-Module Maester) {
        $users = @{ value = @(@{ id = '5b5b5b5b-1111-2222-3333-444444444444'; userPrincipalName = 'sam.member@contoso.com'; userType = 'Member' }) }
        $__MtSession.GraphCache['https://graph.microsoft.com/beta/users?$select=id%2CuserPrincipalName%2CuserType&$top=5&$filter=userType+eq+%27Member%27'] = $users
        $users.value
    }
}
Describe 'PiiTitle' -Tag 'PiiTitle' {
    Context 'PiiTitle' -ForEach @( $MemberUsers ) {
        It "MT.9998: Member should be blocked ($($_.userPrincipalName))" {
            $true | Should -BeTrue
        }
    }
}
'@

            # The html report embeds the results gzip-compressed. Returns a file's text, and for the html report
            # the page followed by the decoded results, so that a check for a value covers both.
            function Read-ReportFile([string] $Path) {
                $content = Get-Content $Path -Raw
                if ($Path -notlike '*.html') { return $content }
                $match = [regex]::Match($content, 'id="maester-report-data" data-encoding="gzip\+base64">([A-Za-z0-9+/=]*)<')
                if (-not $match.Success) { throw "The report has no compressed maester-report-data element: $Path" }
                $stream = [System.IO.MemoryStream]::new([System.Convert]::FromBase64String($match.Groups[1].Value))
                $reader = [System.IO.StreamReader]::new([System.IO.Compression.GZipStream]::new($stream, [System.IO.Compression.CompressionMode]::Decompress))
                try { $content + "`n" + $reader.ReadToEnd() } finally { $reader.Dispose() }
            }

            $script:invokePii = {
                param([hashtable] $Extra)
                $outputFolder = Join-Path $TestDrive ([guid]::NewGuid())
                $params = @{
                    Path                 = $script:piiTestsPath
                    OutputFolder         = $outputFolder
                    OutputFolderFileName = 'Pii'
                    PassThru             = $true
                    SkipGraphConnect     = $true
                    NonInteractive       = $true
                    NoLogo               = $true
                    SkipVersionCheck     = $true
                    DisableTelemetry     = $true
                    # Only the tests above: the built-in tests would all be skipped, and take most of the time.
                    SkipBuiltIn          = $true
                }
                foreach ($name in $Extra.Keys) { $params[$name] = $Extra[$name] }
                $null = Invoke-Maester @params
                $outputFolder
            }
        }

        It 'Redacts the html report when -RedactUserIdentity is used with -ExcludeAssets' {
            $folder = & $script:invokePii @{ RedactUserIdentity = 'HtmlOnly'; ExcludeAssets = $true }

            $html = Read-ReportFile (Join-Path $folder 'Pii.html')
            $html | Should -Not -BeLike '*Jane Doe*'
            $html | Should -Not -BeLike '*jane.doe@contoso.com*'
            $html | Should -Not -BeLike '*9a9a9a9a-1111-2222-3333-444444444444*'
            $html | Should -BeLike '*object-*'

            # HtmlOnly keeps the machine readable export intact
            Get-Content (Join-Path $folder 'Pii.json') -Raw | Should -BeLike '*Jane Doe*'
            Test-Path (Join-Path $folder 'Pii-affected-objects.json') | Should -BeFalse
        }

        It 'Redacts every output with -RedactUserIdentity AllOutputs' {
            $folder = & $script:invokePii @{ RedactUserIdentity = 'AllOutputs' }

            foreach ($file in 'Pii.html', 'Pii.json', 'Pii.md') {
                $content = Read-ReportFile (Join-Path $folder $file)
                $content | Should -Not -BeLike '*Jane Doe*' -Because "$file must be redacted"
                $content | Should -Not -BeLike '*jane.doe@contoso.com*' -Because "$file must be redacted"
            }
            { Get-Content (Join-Path $folder 'Pii.json') -Raw | ConvertFrom-Json } | Should -Not -Throw
        }

        It 'Redacts the results that go to the log, the mail and Teams with -RedactUserIdentity AllOutputs' {
            $script:sent = @{}
            Mock -ModuleName Maester Send-MtMail { $script:sent.Mail = $MaesterResults | ConvertTo-Json -Depth 6 -WarningAction SilentlyContinue }
            Mock -ModuleName Maester Send-MtTeamsMessage { $script:sent.Teams = $MaesterResults | ConvertTo-Json -Depth 6 -WarningAction SilentlyContinue }
            Mock -ModuleName Maester Write-MtRunSummary { $script:sent.Summary = $MaesterResults | ConvertTo-Json -Depth 6 -WarningAction SilentlyContinue }
            Mock -ModuleName Maester Write-MtCIAnnotation { $script:sent.Annotation = $Tests | ConvertTo-Json -Depth 6 -WarningAction SilentlyContinue }
            Mock -ModuleName Maester Get-MtConsoleMode { [pscustomobject]@{ Mode = 'Stream'; Unicode = $false; Ansi = $false; Hyperlink = $false; CI = 'GitHubActions'; Width = 120 } }
            Mock -ModuleName Maester Invoke-Item { }

            $extra = @{ MailRecipient = 'ops@contoso.com'; MailUserId = 'ops@contoso.com'; TeamChannelWebhookUri = 'https://contoso.example/hook'; NonInteractive = $false }
            $null = & $script:invokePii ($extra + @{ RedactUserIdentity = 'AllOutputs' }) 6>&1

            foreach ($output in 'Mail', 'Teams', 'Summary', 'Annotation') {
                $script:sent[$output] | Should -Not -BeNullOrEmpty -Because "the run writes its $output"
                foreach ($identity in 'Jane Doe', 'jane.doe@contoso.com', 'sam.member@contoso.com') {
                    $script:sent[$output] | Should -Not -BeLike "*$identity*" -Because "the $output must be redacted"
                }
            }

            $null = & $script:invokePii ($extra + @{ RedactUserIdentity = 'HtmlOnly' }) 6>&1
            $script:sent.Mail | Should -BeLike '*Jane Doe*' -Because 'HtmlOnly redacts the html report only'
        }

        It 'Redacts a UPN that only appears in a test title from a cached list read' {
            $folder = & $script:invokePii @{ RedactUserIdentity = 'AllOutputs' }

            $json = Get-Content (Join-Path $folder 'Pii.json') -Raw
            $json | Should -BeLike '*MT.9998: Member should be blocked (object-*'
            foreach ($file in 'Pii.html', 'Pii.json', 'Pii.md') {
                Read-ReportFile (Join-Path $folder $file) | Should -Not -BeLike '*sam.member@contoso.com*' -Because "$file must be redacted"
            }
        }

        It 'Collects the affected objects by default' {
            $folder = & $script:invokePii @{}

            Test-Path (Join-Path $folder 'Pii-affected-objects.json') | Should -BeTrue
            Get-Content (Join-Path $folder 'Pii.json') -Raw | Should -BeLike '*"AffectedObjects":*'
            Read-ReportFile (Join-Path $folder 'Pii.html') | Should -BeLike '*"AffectedObjects":*'
        }

        It 'Leaves the affected objects out with -<Switch>' -ForEach @(
            @{ Switch = 'ExcludeAssets' }
            # The name before the page was renamed Assets, kept so that older scripts still run.
            @{ Switch = 'ExcludeAffectedObjects' }
        ) {
            $folder = & $script:invokePii @{ $Switch = $true }

            Test-Path (Join-Path $folder 'Pii-affected-objects.json') | Should -BeFalse
            $json = Get-Content (Join-Path $folder 'Pii.json') -Raw
            $json | Should -Not -BeLike '*"AffectedObjects":*'
            $json | Should -Not -BeLike '*"RelatedObjects":*'
            Read-ReportFile (Join-Path $folder 'Pii.html') | Should -Not -BeLike '*"AffectedObjects":*'
        }

        It 'Embeds only the fields the Assets page reads in the html report' {
            $folder = & $script:invokePii @{ IncludeAffectedObjects = $true }

            $html = Read-ReportFile (Join-Path $folder 'Pii.html')
            $html | Should -BeLike '*"AffectedObjects":*'
            $html | Should -BeLike '*"Referenced":true*'
            $html | Should -Not -BeLike '*"UniqueId":*'
            $html | Should -Not -BeLike '*"RelatedObjects":*'

            # The json output keeps the full records.
            $json = Get-Content (Join-Path $folder 'Pii.json') -Raw
            $json | Should -BeLike '*"UniqueId":*'
            $json | Should -BeLike '*"RelatedObjects":*'
        }

        It 'Writes the objects json as an array even for a single object' {
            $folder = & $script:invokePii @{ IncludeAffectedObjects = $true }

            $affectedObjectsJson = (Get-Content (Join-Path $folder 'Pii-affected-objects.json') -Raw).Trim()
            $affectedObjectsJson | Should -BeLike '`[*'
            # Windows PowerShell's ConvertFrom-Json emits a json array as one object, so enumerate it.
            $objects = @($affectedObjectsJson | ConvertFrom-Json | ForEach-Object { $_ })
            ($objects | Where-Object Type -EQ 'User').UserPrincipalName | Should -Be 'jane.doe@contoso.com'
        }

        It 'Stops capturing related objects once the run is finished' {
            $null = & $script:invokePii @{ IncludeAffectedObjects = $true }

            InModuleScope Maester { $__MtSession.IncludeAffectedObjects } | Should -BeFalse
        }

        It 'Does not leave capture on when the run stops before the tests' {
            $params = @{
                Path               = Join-Path $TestDrive 'does-not-exist'
                RedactUserIdentity = 'HtmlOnly'
                SkipGraphConnect   = $true
                NonInteractive     = $true
                NoLogo             = $true
                SkipVersionCheck   = $true
                DisableTelemetry   = $true
                # No tests at all, so that the run stops before the tests.
                SkipBuiltIn        = $true
            }
            Invoke-Maester @params -ErrorAction SilentlyContinue

            InModuleScope Maester { $__MtSession.IncludeAffectedObjects } | Should -BeFalse
        }

        It 'Redacts the objects csv with -RedactUserIdentity AllOutputs' {
            $folder = & $script:invokePii @{ RedactUserIdentity = 'AllOutputs'; IncludeAffectedObjects = $true; ExportCsv = $true }

            $csv = Get-Content (Join-Path $folder 'Pii-affected-objects.csv') -Raw
            $csv | Should -Not -BeLike '*Jane Doe*'
            $csv | Should -Not -BeLike '*jane.doe@contoso.com*'
            $csv | Should -BeLike '*object-*'
        }
    }
}
