BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue

    function New-EventTest {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper.')]
        param([string] $Folder, [string] $Id, [string] $Body = '$true', [string] $Attribute = '', [string] $Extra = '')
        $null = New-Item -ItemType Directory -Path $Folder -Force
        $name = 'Test-' + ($Id -replace '[^A-Za-z0-9]', '')
        @"
function $name {
    [MaesterTest(Id = '$Id', Title = 'Title of $Id', Severity = 'High', Service = 'None'$Attribute)]
    [CmdletBinding()]
    param($(if ($Extra) { '[object] $Instance' }))
    $Body
}
$Extra
"@ | Set-Content (Join-Path $Folder "Test.$Id.ps1")
        "Description of $Id.`n`n<!--- Results --->`n%TestResult%" | Set-Content (Join-Path $Folder "Test.$Id.md")
    }

    # Runs the tests of a folder and returns the events, the results and the warnings.
    function Invoke-EventRun {
        param([string] $Folder, [scriptblock] $OnEvent, [hashtable] $Extra = @{})
        $events = [System.Collections.Generic.List[object]]::new()
        if (-not $OnEvent) { $OnEvent = { param($e) $events.Add($e) }.GetNewClosure() }
        $parameters = @{
            Path = $Folder; SkipBuiltIn = $true; SkipPack = $true; SkipGraphConnect = $true; NonInteractive = $true; DisableTelemetry = $true
            SkipVersionCheck = $true; OutputFolder = (Join-Path $TestDrive "out-$([guid]::NewGuid())"); PassThru = $true; OnEvent = $OnEvent
        }
        foreach ($key in $Extra.Keys) { $parameters[$key] = $Extra[$key] }
        $results = Invoke-Maester @parameters -WarningVariable warnings -WarningAction SilentlyContinue 6>$null
        [pscustomobject]@{ Events = $events; Results = $results; Warnings = @($warnings | ForEach-Object { [string]$_ }) }
    }

    $mixed = Join-Path $TestDrive 'mixed'
    New-EventTest -Folder $mixed -Id 'CONTOSO.1' -Attribute ", UserImpact = 'Low', ImplementationCost = 'Medium'" -Body 'Write-Warning "Careful"; $true'
    New-EventTest -Folder $mixed -Id 'CONTOSO.2' -Body 'Add-MtTestResultDetail -Result "bad"; $false'
    New-EventTest -Folder $mixed -Id 'CONTOSO.3' -Body 'throw "It broke"'
    New-EventTest -Folder $mixed -Id 'CONTOSO.4' -Body '"Line one", "Line two" | Write-MtTestOutput -Title "A tool"; Write-MtTestProgress -Stage "Export" -Completed 2 -Total 5 -ErrorMessage "Users failed"; $true'
}

Describe 'Invoke-Maester -OnEvent' {
    Context 'A run with tests that pass, fail and break' {
        BeforeAll {
            $run = Invoke-EventRun -Folder $mixed
            $events = $run.Events
        }

        It 'Numbers the events from 1 without gaps, with the format version and a UTC time' {
            $events.Count | Should -BeGreaterThan 10
            for ($i = 0; $i -lt $events.Count; $i++) { $events[$i].seq | Should -Be ($i + 1) }
            $events.v | Sort-Object -Unique | Should -Be 1
            $events | ForEach-Object { $_.time | Should -Match '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$' }
        }

        It 'Starts with run.started, ends with run.finished and names the phases in order' {
            $events[0].type | Should -Be 'run.started'
            $events[0].phases | Should -Be @('Prepare', 'Run tests', 'Results', 'Reports')
            $events[-1].type | Should -Be 'run.finished'
            @($events | Where-Object type -EQ 'phase').name | Should -Be @('Prepare', 'Run tests', 'Results', 'Reports')
            @($events | Where-Object type -EQ 'tenant').Count | Should -Be 1
        }

        It 'Sends the plan before the first test, with the attributes of each test' {
            $types = @($events.type)
            $types.IndexOf('plan') | Should -BeLessThan $types.IndexOf('test.started')
            $plan = $events | Where-Object type -EQ 'plan'
            $plan.total | Should -Be 4
            $plan.tests.id | Should -Be @('CONTOSO.1', 'CONTOSO.2', 'CONTOSO.3', 'CONTOSO.4')
            $plan.tests[0].title | Should -Be 'Title of CONTOSO.1'
            $plan.tests[0].severity | Should -Be 'High'
            $plan.tests[0].userImpact | Should -Be 'Low'
            $plan.tests[0].implementationCost | Should -Be 'Medium'
        }

        It 'Sends each start and result, with the result the report has' {
            @($events | Where-Object type -EQ 'test.started').id | Should -Be @('CONTOSO.1', 'CONTOSO.2', 'CONTOSO.3', 'CONTOSO.4')
            foreach ($finished in $events | Where-Object type -EQ 'test.finished') {
                $row = $run.Results.Tests | Where-Object Id -EQ $finished.id
                $finished.result | Should -Be $row.Result
                $finished.seconds | Should -BeOfType [double]
            }
            ($events | Where-Object { $_.type -eq 'test.finished' -and $_.id -eq 'CONTOSO.3' }).reason | Should -Match 'It broke'
        }

        It 'Counts the results in run.finished as the results do' {
            $last = $events[-1]
            $last.completed | Should -BeTrue
            $last.total | Should -Be $run.Results.TotalCount
            $last.passed | Should -Be 2
            $last.failed | Should -Be 1
            $last.errors | Should -Be 1
        }

        It 'Sends what a test writes with its ID' {
            $output = @($events | Where-Object type -EQ 'output')
            $output.testId | Sort-Object -Unique | Should -Be 'CONTOSO.4'
            $output.kind | Should -Be @('title', 'text', 'text', 'progress', 'error')
            ($output | Where-Object kind -EQ 'text').text | Should -Be @('Line one', 'Line two')
            $progress = ($output | Where-Object kind -EQ 'progress').progress
            $progress.stage | Should -Be 'Export'
            $progress.completed | Should -Be 2
            $progress.total | Should -Be 5
            ($output | Where-Object kind -EQ 'error').text | Should -Be 'Users failed'
        }

        It 'Sends the warnings of a test as log events' {
            $log = @($events | Where-Object { $_.type -eq 'log' -and $_.level -eq 'warning' -and $_.testId -eq 'CONTOSO.1' })
            $log.message | Should -Be 'Careful'
        }

        It 'Can be written as JSON' {
            foreach ($e in $events) { ($e | ConvertTo-Json -Depth 6 -Compress | ConvertFrom-Json).type | Should -Be $e.type }
        }

        It 'Leaves nothing in the session and nothing in the command of the results' {
            InModuleScope Maester { $__MtSession.RunEvents } | Should -BeNullOrEmpty
            $run.Results.InvokeCommand | Should -Not -Match 'OnEvent'
            ($run.Results | ConvertTo-Json -Depth 3 -WarningAction SilentlyContinue) | Should -Not -Match 'OnEvent'
        }
    }

    It 'Sends the same events in <Mode> mode and with -Verbosity <Verbosity>' -TestCases @(
        @{ Mode = 'Plain'; Verbosity = 'None' }
        @{ Mode = 'Stream'; Verbosity = 'Detailed' }
        @{ Mode = 'Interactive'; Verbosity = 'None' }
    ) {
        $run = Invoke-EventRun -Folder $mixed -Extra @{ OutputMode = $Mode; Verbosity = $Verbosity; NoLogo = $true }
        @($run.Events | Where-Object type -EQ 'test.finished').Count | Should -Be 4
        @($run.Events | Where-Object type -EQ 'output').Count | Should -Be 5
        @($run.Events | Where-Object type -EQ 'phase').Count | Should -Be 4
        $run.Events[-1].completed | Should -BeTrue
    }

    It 'Sends the output of an instance source before the plan, with the ID of the family' {
        $folder = Join-Path $TestDrive 'family'
        New-EventTest -Folder $folder -Id 'CONTOSO.5' -Attribute ", InstanceSource = 'Get-EventInstance'" -Extra @'
function Get-EventInstance {
    'Working' | Write-MtTestOutput
    [pscustomobject]@{ Id = 'A'; Title = 'First'; Severity = 'Low' }
    [pscustomobject]@{ Id = 'B'; Title = 'Second' }
}
'@
        $events = (Invoke-EventRun -Folder $folder).Events
        $output = $events | Where-Object type -EQ 'output'
        $output.testId | Should -Be 'CONTOSO.5'
        $plan = $events | Where-Object type -EQ 'plan'
        $output.seq | Should -BeLessThan $plan.seq
        $plan.tests.id | Should -Be @('CONTOSO.5.A', 'CONTOSO.5.B')
        $plan.tests.title | Should -Be @('First', 'Second')
        $plan.tests.severity | Should -Be @('Low', 'High')
    }

    It 'Reports the tests of the run when an instance source runs a test of its own' {
        $inner = Join-Path $TestDrive 'inner'
        New-EventTest -Folder $inner -Id 'CONTOSO.8'
        $folder = Join-Path $TestDrive 'nested'
        New-EventTest -Folder $folder -Id 'CONTOSO.7' -Attribute ", InstanceSource = 'Get-NestedInstance'" -Extra @"
function Get-NestedInstance {
    `$null = Invoke-MtTest -Path '$inner' 6>`$null
    [pscustomobject]@{ Id = 'A'; Title = 'First' }
}
"@
        $events = (Invoke-EventRun -Folder $folder).Events
        @($events | Where-Object type -EQ 'plan').tests.id | Should -Be 'CONTOSO.7.A'
        @($events | Where-Object type -EQ 'test.finished').id | Should -Be 'CONTOSO.7.A'
    }

    It 'Names the tests that have a result before the tests start' {
        $folder = Join-Path $TestDrive 'decided'
        New-EventTest -Folder $folder -Id 'CONTOSO.6'
        (Get-Content (Join-Path $folder 'Test.CONTOSO.6.ps1') -Raw).Replace("Service = 'None'", "Service = 'Teams'") | Set-Content (Join-Path $folder 'Test.CONTOSO.6.ps1')
        $plan = (Invoke-EventRun -Folder $folder).Events | Where-Object type -EQ 'plan'
        $plan.total | Should -Be 0
        $plan.decided[0].id | Should -Be 'CONTOSO.6'
        $plan.decided[0].result | Should -Be 'Skipped'
        $plan.decided[0].reason | Should -Not -BeNullOrEmpty
    }

    It 'Finishes the run and warns once when the script block throws' {
        $seen = [System.Collections.Generic.List[string]]::new()
        $handler = { param($e) $seen.Add($e.type); if ($e.type -eq 'test.started') { throw 'Handler broke' } }.GetNewClosure()
        $run = Invoke-EventRun -Folder $mixed -OnEvent $handler
        $run.Results.PassedCount | Should -Be 2
        $run.Results.TotalCount | Should -Be 4
        $seen[-1] | Should -Be 'test.started'
        @($run.Warnings -match 'OnEvent').Count | Should -Be 1
        $run.Warnings -match 'OnEvent' | Should -Match 'test\.started.*Handler broke'
    }

    It 'Is not affected by what the script block returns, writes or breaks out of' {
        $handler = { param($e) 'returned'; Write-Warning 'From the handler'; Write-Host 'Seen'; $e.type = 'changed'; Invoke-MtGraphRequest -RelativeUri 'x' -ErrorAction SilentlyContinue 2>$null; break }
        $run = Invoke-EventRun -Folder $mixed -OnEvent $handler
        @($run.Results).Count | Should -Be 1
        $run.Results.TotalCount | Should -Be 4
        $run.Results.PassedCount | Should -Be 2
        $run.Results.Tests.Diagnostics | Should -Not -Match 'From the handler'
    }

    It 'Says that a run that stops early did not complete' {
        $events = [System.Collections.Generic.List[object]]::new()
        $handler = { param($e) $events.Add($e) }.GetNewClosure()
        { Invoke-EventRun -Folder $mixed -OnEvent $handler -Extra @{ Tag = 'All' } } | Should -Throw '*removed in Maester 3.0*'
        $events[-1].type | Should -Be 'run.finished'
        $events[-1].completed | Should -BeFalse
        InModuleScope Maester { $__MtSession.RunEvents } | Should -BeNullOrEmpty
    }

    It 'Sends no events and gives the same results without -OnEvent' {
        Mock -ModuleName Maester Send-MtRunEvent { }
        $parameters = @{
            Path = $mixed; SkipBuiltIn = $true; SkipPack = $true; SkipGraphConnect = $true; NonInteractive = $true; DisableTelemetry = $true
            SkipVersionCheck = $true; OutputFolder = (Join-Path $TestDrive 'plain'); PassThru = $true; WarningAction = 'SilentlyContinue'
        }
        (Invoke-Maester @parameters 6>$null).TotalCount | Should -Be 4
        # The helpers that are called for every message return before they send anything.
        Should -Invoke -ModuleName Maester Send-MtRunEvent -Times 0 -Exactly
    }
}

Describe 'The request events of a run' {
    BeforeEach {
        $seen = [System.Collections.Generic.List[object]]::new()
        $handler = { param($e) $seen.Add($e) }.GetNewClosure()
        InModuleScope Maester -Parameters @{ Handler = $handler } {
            Clear-MtGraphCache
            $__MtSession.ExoCache = @{}
            $__MtSession.RunEvents = @{ Script = $Handler; Sequence = 0; Sending = $false; Failure = $null; Error = $null; TestId = 'CONTOSO.1'; Messages = @() }
        }
    }
    AfterEach { InModuleScope Maester { $__MtSession.RunEvents = $null; $__MtSession.ExoCache = @{}; Clear-MtGraphCache } }

    It 'Reports a Graph request and its answer from the cache' {
        Mock -ModuleName Maester Invoke-MtGraphTransport { [pscustomobject]@{ value = 1 } }
        InModuleScope Maester { 1..2 | ForEach-Object { $null = Invoke-MtGraphRequestCache -Uri 'https://graph.microsoft.com/v1.0/users?$skiptoken=abc123&$top=5' -OutputType PSObject } }
        $seen.Count | Should -Be 2
        $seen[0].testId | Should -Be 'CONTOSO.1'
        $seen[0].service | Should -Be 'Graph'
        $seen[0].method | Should -Be 'GET'
        $seen[0].path | Should -Be 'v1.0/users?$skiptoken=...&$top=5'
        $seen[0].status | Should -Be 200
        $seen.cached | Should -Be @($false, $true)
        $seen.retry | Should -Be @(0, 0)
    }

    It 'Reports a failed request and passes its error on' {
        Mock -ModuleName Maester Invoke-MtGraphTransport { throw 'No answer' }
        { InModuleScope Maester { Invoke-MtGraphRequestCache -Uri 'v1.0/users' } } | Should -Throw 'No answer'
        $seen.Count | Should -Be 1
        $seen[0].ok | Should -BeFalse
        $seen[0].status | Should -BeNullOrEmpty
    }

    It 'Keeps what the script block writes out of the answer, also when it breaks out' {
        Mock -ModuleName Maester Invoke-MtGraphTransport { [pscustomobject]@{ value = 1 } }
        InModuleScope Maester {
            $__MtSession.RunEvents.Script = { 'leak'; break }
            @(Invoke-MtGraphRequestCache -Uri 'v1.0/organization' -OutputType PSObject).Count | Should -Be 1
        }
    }

    It 'Has no status for an Azure request without an answer' {
        InModuleScope Maester {
            function Get-AzureAnswer { throw 'No answer' }
            Set-Alias -Name Invoke-AzRest -Value Get-AzureAnswer -Scope Local
            $result = [pscustomobject]@{ StatusCode = 200 }
            { Invoke-MtAzureRequest -RelativeUri 'subscriptions' } | Should -Throw 'No answer'
            $result.StatusCode | Should -Be 200
        }
        $seen[0].ok | Should -BeFalse
        $seen[0].status | Should -BeNullOrEmpty
    }

    It 'Counts the requests of a batch' {
        Mock -ModuleName Maester Invoke-MtGraphTransport { [pscustomobject]@{ responses = @(1, 2, 3) } }
        InModuleScope Maester { $null = Invoke-MtGraphRequestCache -Uri 'v1.0/$batch' -Method POST -Body '{"secret":"body"}' }
        $seen[0].batch | Should -Be 3
        $seen[0] | ConvertTo-Json | Should -Not -Match 'secret'
    }

    It 'Reports an Exchange command by its name' {
        InModuleScope Maester {
            function Get-RemoteDomain { 'domain' }
            1..2 | ForEach-Object { Get-MtExo -Request RemoteDomain | Should -Be 'domain' }
        }
        $seen.path | Should -Be @('Get-RemoteDomain', 'Get-RemoteDomain')
        $seen.method | Should -Be @('PS', 'PS')
        $seen.cached | Should -Be @($false, $true)
    }

    It 'Reports an Azure request without its host' {
        InModuleScope Maester {
            # An alias, as in Az.Accounts: when that module is loaded, its alias would win over a function.
            function Get-AzureAnswer { [pscustomobject]@{ StatusCode = 403; Content = '{}' } }
            Set-Alias -Name Invoke-AzRest -Value Get-AzureAnswer -Scope Local
            Invoke-MtAzureRequest -RelativeUri 'subscriptions' | Should -BeNullOrEmpty
        }
        $seen[0].service | Should -Be 'Azure'
        $seen[0].path | Should -Match '^subscriptions\?api-version='
        $seen[0].status | Should -Be 403
        $seen[0].ok | Should -BeFalse
    }
}

Describe 'The log events of a run' {
    It 'Sends only the warnings written before it started, so a script block that warns cannot keep it going' {
        $count = InModuleScope Maester {
            $records = [System.Collections.ArrayList]::new()
            $null = $records.Add([System.Management.Automation.WarningRecord]::new('first'))
            $list = @{ Level = 'warning'; Records = $records; Read = 0 }
            $sent = [System.Collections.Generic.List[object]]::new()
            # The script block adds a warning for every log event, as a callback that warns would.
            $handler = { param($e) $sent.Add($e); $null = $records.Add([System.Management.Automation.WarningRecord]::new('again')) }.GetNewClosure()
            $__MtSession.RunEvents = @{ Script = $handler; Sequence = 0; Sending = $false; Failure = $null; Error = $null; TestId = $null; Messages = @($list) }
            try { Send-MtRunMessageEvent } finally { $__MtSession.RunEvents = $null }
            $sent.Count
        }
        $count | Should -Be 1
    }
}
