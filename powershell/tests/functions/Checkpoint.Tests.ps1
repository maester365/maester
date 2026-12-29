BeforeAll {
    $script:OutputModeBefore = $env:MAESTER_OUTPUT_MODE
    $env:MAESTER_OUTPUT_MODE = 'Stream'
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force -WarningAction SilentlyContinue

    # A test that writes a line to a log when it runs, so a test can count how often it ran.
    function New-CheckpointTest {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper.')]
        param([string] $Folder, [string] $Id, [string] $Body = '$true')
        $null = New-Item -ItemType Directory -Path $Folder -Force
        @"
function Test-$($Id -replace '[^A-Za-z0-9]', '') {
    [MaesterTest(Id = '$Id', Title = 'Title of $Id', Severity = 'High', Service = 'None')]
    [CmdletBinding()]
    param()
    Add-Content -LiteralPath '$Folder/ran.log' -Value '$Id'
    $Body
}
"@ | Set-Content (Join-Path $Folder "Test.$Id.ps1")
        "Description of $Id.`n`n<!--- Results --->`n%TestResult%" | Set-Content (Join-Path $Folder "Test.$Id.md")
    }

    # Runs the tests of a folder with a checkpoint. -StopAfter leaves the checkpoint as a process that was stopped when
    # it got the finished event of that test does: its result is not saved, those before it are.
    function Invoke-CheckpointRun {
        param([string] $Folder, [string] $StopAfter, [hashtable] $Extra = @{})
        $events = [System.Collections.Generic.List[object]]::new()
        $stopped = @{ Bytes = $null }
        $onEvent = {
            param($e)
            $events.Add($e)
            if ($StopAfter -and $e.type -eq 'test.finished' -and $e.id -eq $StopAfter) {
                $stopped.Bytes = & (Get-Module Maester) {
                    $stream = $__MtSession.RunCheckpoint.Stream
                    $bytes = [byte[]]::new($stream.Length)
                    $null = $stream.Seek(0, 'Begin')
                    $stream.ReadExactly($bytes, 0, $bytes.Length)
                    , $bytes
                }
            }
        }.GetNewClosure()
        Remove-Item "$Folder/ran.log" -ErrorAction Ignore
        $parameters = @{
            Path = $Folder; SkipBuiltIn = $true; SkipPack = $true; SkipGraphConnect = $true; NonInteractive = $true; DisableTelemetry = $true
            SkipVersionCheck = $true; OutputFolder = (Join-Path $TestDrive "out-$([guid]::NewGuid())"); PassThru = $true; OnEvent = $onEvent
            CheckpointPath = "$Folder.checkpoint"
        }
        foreach ($key in $Extra.Keys) { $parameters[$key] = $Extra[$key] }
        $results = Invoke-Maester @parameters -WarningVariable warnings -WarningAction SilentlyContinue 6>$null
        if ($StopAfter) { [System.IO.File]::WriteAllBytes("$Folder.checkpoint", $stopped.Bytes) }
        [pscustomobject]@{
            Events = $events; Results = $results; Warnings = @($warnings | ForEach-Object { [string]$_ })
            Ran = @(if (Test-Path "$Folder/ran.log") { Get-Content "$Folder/ran.log" }); Output = $parameters.OutputFolder
        }
    }
}

AfterAll {
    $env:MAESTER_OUTPUT_MODE = $script:OutputModeBefore
}

Describe 'Invoke-Maester -CheckpointPath' {
    BeforeEach {
        $folder = Join-Path $TestDrive "tests-$([guid]::NewGuid())"
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.1' -Body 'Add-MtTestResultDetail -Result "All is well on 2026-01-01"; $true'
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.2' -Body 'Add-MtTestResultDetail -Result "bad"; $false'
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.3' -Body 'if (Test-Path "$PSScriptRoot/fixed") { $true } else { throw "It broke" }'
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.4'
    }

    It 'Deletes the file when the run is complete, and adds nothing to its results' {
        $run = Invoke-CheckpointRun -Folder $folder
        $run.Ran | Should -HaveCount 4
        "$folder.checkpoint" | Should -Not -Exist
        $run.Results.PSObject.Properties.Name | Should -Not -Contain 'Continued'
        $run.Results.InvokeCommand | Should -Not -Match 'Checkpoint'
    }

    It 'Continues a stopped run: saved tests keep their result, the others run, and there is one report' {
        $first = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.4'
        $first.Ran | Should -HaveCount 4
        "$folder.checkpoint" | Should -Exist
        $null = New-Item "$folder/fixed"

        $second = Invoke-CheckpointRun -Folder $folder
        # CONTOSO.3 ended in an error and CONTOSO.4 was finished but not saved: both run again.
        $second.Ran | Sort-Object | Should -Be 'CONTOSO.3', 'CONTOSO.4'
        $second.Results.TotalCount | Should -Be 4
        $second.Results.PassedCount | Should -Be 3
        $second.Results.FailedCount | Should -Be 1
        ($second.Results.Tests | Where-Object Id -EQ 'CONTOSO.1').ResultDetail.TestResult | Should -Match "All is well on 2026-01-01"
        $second.Results.Continued.ContinuedAt | Should -HaveCount 1
        @(Get-ChildItem $second.Output -Filter '*.html') | Should -HaveCount 1
        "$folder.checkpoint" | Should -Not -Exist

        $plan = $second.Events | Where-Object type -EQ 'plan'
        $plan.total | Should -Be 2
        @($plan.decided | Where-Object saved).id | Sort-Object | Should -Be 'CONTOSO.1', 'CONTOSO.2'
    }

    It 'Gives a saved test the same row as a run without a break' {
        $whole = Invoke-CheckpointRun -Folder $folder
        $null = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.4'
        $continued = Invoke-CheckpointRun -Folder $folder
        foreach ($id in 'CONTOSO.1', 'CONTOSO.2') {
            $rows = foreach ($run in $whole, $continued) { $run.Results.Tests | Where-Object Id -EQ $id | Select-Object * -ExcludeProperty Duration | ConvertTo-Json -Depth 8 }
            $rows[1] | Should -Be $rows[0]
        }
    }

    It 'Runs a test again when its file changed' {
        $null = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.4'
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.2' -Body '$true'
        (Invoke-CheckpointRun -Folder $folder).Ran | Should -Contain 'CONTOSO.2'
    }

    It 'Starts again when the config changed, and says so' {
        $null = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.4'
        $run = Invoke-CheckpointRun -Folder $folder -Extra @{ Config = @{ GlobalSettings = @{ EmergencyAccessAccounts = @() }; TestSettings = @(@{ Id = 'CONTOSO.1'; Severity = 'Low' }) } }
        $run.Ran | Should -HaveCount 4
        $run.Warnings -join "`n" | Should -Match 'cannot be continued because the options'
    }

    It 'Runs a test again when one of its requests was refused' {
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.2' -Body '& (Get-Module Maester) { Send-MtRunRequestEvent -Service Graph -Path "/v1.0/users" -Status 403 -Failed }; $false'
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.1' -Body '& (Get-Module Maester) { Send-MtRunRequestEvent -Service Graph -Path "/v1.0/users" -Status 503 -Failed; Send-MtRunRequestEvent -Service Graph -Path "/v1.0/users" -Status 200 }; $true'
        $null = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.4'
        $second = Invoke-CheckpointRun -Folder $folder
        $second.Ran | Should -Contain 'CONTOSO.2'
        $second.Ran | Should -Not -Contain 'CONTOSO.1' -Because 'the retry got an answer'
    }

    It 'Runs a test again when a request in a batch was refused, and keeps one that was answered <_> after a retry' -ForEach 400, 404 {
        Mock -ModuleName Maester Invoke-MtGraphRequestCache {
            [pscustomobject]@{ responses = @(
                    [pscustomobject]@{ id = '0'; status = 200; body = [pscustomobject]@{ id = 'a' } }
                    [pscustomobject]@{ id = '1'; status = 403; body = [pscustomobject]@{ error = [pscustomobject]@{ code = 'Forbidden'; message = 'No' } } }
                ) }
        }
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.2' -Body 'try { $null = Invoke-MtGraphRequest -RelativeUri "users/a", "users/b" -DisablePaging } catch { Write-Verbose "refused" }; $false'
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.1' -Body "& (Get-Module Maester) { Send-MtRunRequestEvent -Service Graph -Path '/v1.0/users' -Status 500 -Failed; Send-MtRunRequestEvent -Service Graph -Path '/v1.0/users' -Status $_ -Failed }; `$true"
        Mock -ModuleName Maester Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-000000000000'; Environment = 'Global' } }
        $null = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.4'
        Should -Invoke -ModuleName Maester Invoke-MtGraphRequestCache -Times 1 -ParameterFilter { $Method -eq 'POST' }
        $second = Invoke-CheckpointRun -Folder $folder
        $second.Ran | Should -Contain 'CONTOSO.2'
        $second.Ran | Should -Not -Contain 'CONTOSO.1'
    }

    It 'Runs a test again when its service is connected as another account' {
        $file = Join-Path $folder 'Test.CONTOSO.1.ps1'
        (Get-Content $file -Raw).Replace("Service = 'None'", "Service = 'GitHub'") | Set-Content $file
        $connect = { param($login, $uri) & (Get-Module Maester) { param($l, $u) $__MtSession.GitHubConnection = [pscustomobject]@{ Connected = $true; Organization = 'contoso'; ApiBaseUri = $u; TokenLogin = $l } } $login $uri }
        try {
            & $connect 'first' 'https://api.github.com'
            $null = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.4'
            $bytes = [System.IO.File]::ReadAllBytes("$folder.checkpoint")
            (Invoke-CheckpointRun -Folder $folder).Ran | Should -Not -Contain 'CONTOSO.1'
            foreach ($other in @('second', 'https://api.github.com'), @('first', 'https://api.contoso.ghe.com')) {
                [System.IO.File]::WriteAllBytes("$folder.checkpoint", $bytes)
                & $connect @other
                (Invoke-CheckpointRun -Folder $folder).Ran | Should -Contain 'CONTOSO.1' -Because "$other is another connection"
            }
        } finally {
            & (Get-Module Maester) { $__MtSession.GitHubConnection = $null }
        }
    }

    It 'Keeps the fact of the later test when the earlier one runs again, and the attachments in order with one of each name' {
        $fact = 'Add-MtAffectedObjectFact -Type User -Id "fa4efa4e-0000-4000-8000-000000000c01" -Source "Contoso" -Fact @{ Name = "State"; Value = "VALUE" }; Add-MtTestResultDetail -Result "See [user](https://entra.microsoft.com/#view/Microsoft_AAD_UsersAndTenants/UserProfileMenuBlade/~/overview/userId/fa4efa4e-0000-4000-8000-000000000c01)"; $false'
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.1' -Body ('& (Get-Module Maester) { Send-MtRunRequestEvent -Service Graph -Path "/v1.0/users" -Status 403 -Failed }; Add-MtReportAttachment -Name "First" -Content "<!DOCTYPE html><html><body>x</body></html>"; ' + $fact.Replace('VALUE', 'earlier'))
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.2' -Body ('1..2 | ForEach-Object { Add-MtReportAttachment -Name "Notes" -Content "<!DOCTYPE html><html><body>$_</body></html>" }; ' + $fact.Replace('VALUE', 'later'))
        $whole = Invoke-CheckpointRun -Folder $folder
        $null = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.4'
        $run = Invoke-CheckpointRun -Folder $folder
        $run.Ran | Should -Contain 'CONTOSO.1'
        $run.Ran | Should -Not -Contain 'CONTOSO.2'
        $whole.Results.AffectedObjects.Facts.Value | Should -Be 'later'
        $run.Results.AffectedObjects.Facts.Value | Should -Be 'later'
        $run.Results.Attachments.Name | Should -Be 'First', 'Notes'
    }

    It 'Tells the versions of Graph apart, and a request in a batch from one of its own' {
        $path = 'users/fa4efa4e-0000-4000-8000-000000000001'
        $left = & (Get-Module Maester) {
            param($path)
            $batch = { param($status) [pscustomobject]@{ responses = @(foreach ($id in 0, 1) { [pscustomobject]@{ id = "$id"; status = $status; headers = $null; body = [pscustomobject]@{ id = "u$id" } } }) } }
            Mock Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-0000000000aa'; Environment = 'Global' } }
            Mock Invoke-MtGraphTransport { if ("$Uri" -like '*batch') { & $batch $script:batchStatus } else { [pscustomobject]@{ id = 'one' } } }
            $before = $__MtSession.RunEvents
            try {
                $__MtSession.RunEvents = @{ FailedRequests = [System.Collections.Generic.HashSet[string]]::new(); OnEvent = { } }
                $count = { $__MtSession.RunEvents.FailedRequests.Count }
                $script:batchStatus = 403
                try { $null = Invoke-MtGraphRequest -RelativeUri $path, "$path/manager" -ApiVersion v1.0 -DisableCache -ErrorAction Stop } catch { Write-Verbose 'Refused, as it should be.' }
                & $count
                $script:batchStatus = 200
                $null = Invoke-MtGraphRequest -RelativeUri $path, "$path/manager" -ApiVersion beta -DisableCache
                & $count
                $null = Invoke-MtGraphRequest -RelativeUri $path -ApiVersion v1.0 -DisableCache
                & $count
            } finally { $__MtSession.RunEvents = $before }
        } $path
        $left | Should -Be 2, 2, 1
    }

    It 'Keeps the requests of a batch that got no answer until each of them is answered' {
        $left = & (Get-Module Maester) {
            Mock Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-0000000000aa'; Environment = 'Global' } }
            Mock Invoke-MtGraphTransport {
                if ($script:batchFails) { throw 'The connection was closed.' }
                [pscustomobject]@{ responses = @(foreach ($id in 0, 1) { [pscustomobject]@{ id = "$id"; status = 200; headers = $null; body = [pscustomobject]@{ id = "u$id" } } }) }
            }
            $before = $__MtSession.RunEvents
            try {
                $__MtSession.RunEvents = @{ FailedRequests = [System.Collections.Generic.HashSet[string]]::new(); OnEvent = { } }
                $script:batchFails = $true
                try { $null = Invoke-MtGraphRequest -RelativeUri 'users/a', 'users/b' -DisableCache -ErrorAction Stop } catch { $_.Exception.Message }
                $script:batchFails = $false
                foreach ($kind in 'groups', 'users') {
                    $null = Invoke-MtGraphRequest -RelativeUri "$kind/a", "$kind/b" -DisableCache
                    $__MtSession.RunEvents.FailedRequests.Count
                }
            } finally { $__MtSession.RunEvents = $before }
        }
        $left[0] | Should -Match 'The connection was closed'
        $left[1..2] | Should -Be 2, 0
    }

    It 'Clears a failed batch when its requests are answered one by one, and keeps those of a later part that was never sent' {
        $left = & (Get-Module Maester) {
            Mock Get-MgContext { [pscustomobject]@{ TenantId = 'fa4efa4e-0000-4000-8000-0000000000aa'; Environment = 'Global' } }
            Mock Invoke-MtGraphTransport {
                if ("$Uri" -notlike '*batch') { return [pscustomobject]@{ id = 'one' } }
                if ($script:batchFails) { throw 'The connection was closed.' }
                [pscustomobject]@{ responses = @(foreach ($request in ($Body | ConvertFrom-Json).requests) { [pscustomobject]@{ id = $request.id; status = $(if ($request.id -eq '0') { 403 } else { 200 }); headers = $null; body = [pscustomobject]@{ id = "u$($request.id)" } } }) }
            }
            $before = $__MtSession.RunEvents
            try {
                $__MtSession.RunEvents = @{ FailedRequests = [System.Collections.Generic.HashSet[string]]::new(); OnEvent = { } }
                $failed = $__MtSession.RunEvents.FailedRequests
                $script:batchFails = $true
                try { $null = Invoke-MtGraphRequest -RelativeUri 'users/a', 'users/b' -DisableCache -ErrorAction Stop } catch { Write-Verbose 'Failed, as it should.' }
                foreach ($user in 'a', 'b') { $null = Invoke-MtGraphRequest -RelativeUri "users/$user" -DisableCache }
                $failed.Count

                # 25 requests go in two parts. The first request is refused, so the second part is never sent.
                $script:batchFails = $false
                try { $null = Invoke-MtGraphRequest -RelativeUri @(1..25 | ForEach-Object { "users/u$_" }) -DisableCache -ErrorAction Stop } catch { Write-Verbose 'Refused, as it should be.' }
                $null = Invoke-MtGraphRequest -RelativeUri 'users/u1' -DisableCache
                $failed.Count
            } finally { $__MtSession.RunEvents = $before }
        }
        $left | Should -Be 0, 5
    }

    It 'Puts back one attachment when two saved tests replaced each other''s' {
        $names = & (Get-Module Maester) {
            $before = $__MtSession.ReportAttachments
            try {
                $__MtSession.ReportAttachments = $null
                foreach ($id in 'one', 'two') {
                    Restore-MtRunCheckpointFact -Fact @() -Attachment ([pscustomobject]@{ Id = $id; Name = 'Notes'; TestId = 'CONTOSO.9' }), ([pscustomobject]@{ Id = "other $id"; Name = 'Notes'; TestId = $id })
                }
                $__MtSession.ReportAttachments.Id
            } finally { $__MtSession.ReportAttachments = $before }
        }
        $names | Should -Be 'other one', 'two', 'other two'
    }

    It 'Gives an instance the same hash whatever the order of its keys, and not of its lists' {
        $row = [pscustomobject]@{ Test = [pscustomobject]@{ BuiltIn = $true; Service = @() }; EffectiveParameters = @(); TimeoutSeconds = 0 }
        $hash = { param($data) & (Get-Module Maester) { param($r, $d) Get-MtTestCheckpointHash -PlanRow $r -Instance ([pscustomobject]@{ Id = 'i1'; Data = $d }) -FileHash @{} -Connection @{} } $row $data }
        $one = & $hash ([ordered]@{ name = 'x'; list = 1, 2; inner = [ordered]@{ a = $true; b = $null } })
        & $hash ([ordered]@{ inner = [ordered]@{ b = $null; a = $true }; list = 1, 2; name = 'x' }) | Should -Be $one
        & $hash ([ordered]@{ name = 'x'; list = 2, 1; inner = [ordered]@{ a = $true; b = $null } }) | Should -Not -Be $one
        & $hash ([ordered]@{ name = 'x'; list = 1, 2; inner = [ordered]@{ a = $null; b = $true } }) | Should -Not -Be $one
    }

    It 'Runs a test again when its service is connected with cmdlets that do not say as whom' -ForEach @(
        @{ Service = 'Teams'; ModuleName = 'MicrosoftTeams' }
        @{ Service = 'SharePointOnline'; ModuleName = 'PnP.PowerShell' }
    ) {
        $imported = New-Module -Name $ModuleName -ScriptBlock { } | Import-Module -PassThru -Global
        try {
            $lines = foreach ($i in 1, 2) { & (Get-Module Maester) { param($s) Get-MtCheckpointConnection -Service $s } $Service }
            $lines | Should -HaveCount 2
            $lines[0] | Should -Not -Be $lines[1]
        } finally { $imported | Remove-Module -Force }
        & (Get-Module Maester) { param($s) Get-MtCheckpointConnection -Service $s } $Service | Should -BeNullOrEmpty
    }

    It 'Tells apart instances that differ in deeply nested data, and does not use a result when it cannot tell' {
        $hash = { param($depth, $leaf)
            $data = $leaf
            foreach ($i in 1..$depth) { $data = @{ next = $data } }
            $row = [pscustomobject]@{ Test = [pscustomobject]@{ BuiltIn = $true; Service = @() }; EffectiveParameters = @(); TimeoutSeconds = 0 }
            & (Get-Module Maester) { param($r, $d) Get-MtTestCheckpointHash -PlanRow $r -Instance ([pscustomobject]@{ Id = 'i1'; Data = $d }) -FileHash @{} -Connection @{} } $row $data
        }
        (& $hash 6 'old') | Should -Be (& $hash 6 'old')
        (& $hash 6 'old') | Should -Not -Be (& $hash 6 'new')
        (& $hash 30 'old') | Should -Not -Be (& $hash 30 'old')
    }

    It 'Saves and continues without -OnEvent' {
        $parameters = @{ Path = $folder; SkipBuiltIn = $true; SkipPack = $true; SkipGraphConnect = $true; NonInteractive = $true; DisableTelemetry = $true; SkipVersionCheck = $true; PassThru = $true; OutputFolder = "$folder-out"; CheckpointPath = "$folder.checkpoint" }
        $null = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.4'
        (Invoke-Maester @parameters 6>$null 3>$null).Continued | Should -Not -BeNullOrEmpty
        & (Get-Module Maester) { $__MtSession.RunEvents } | Should -BeNullOrEmpty
    }

    It 'Keeps the instances of a family, with the facts and attachments their tests recorded' {
        @'
function Get-ContosoInstance {
    [CmdletBinding()] param()
    foreach ($i in 1..2) { [pscustomobject]@{ Id = "i$i"; Title = "Instance $i" } }
}
function Test-ContosoFamily {
    [MaesterTest(Id = 'CONTOSO.0', Title = 'Family', Severity = 'High', Service = 'None', InstanceSource = 'Get-ContosoInstance')]
    [CmdletBinding()] param([object] $Instance)
    Add-Content -LiteralPath "$PSScriptRoot/ran.log" -Value "CONTOSO.0.$($Instance.Id)"
    Add-MtAffectedObjectFact -Type User -Id 'fa4efa4e-0000-4000-8000-000000000c01' -Source 'Contoso' -Fact @{ Name = "From $($Instance.Id)"; Value = 'Yes' }
    Add-MtReportAttachment -Name "Notes $($Instance.Id)" -Content '<!DOCTYPE html><html><body>x</body></html>'
    Add-MtTestResultDetail -Result 'See [user](https://entra.microsoft.com/#view/Microsoft_AAD_UsersAndTenants/UserProfileMenuBlade/~/overview/userId/fa4efa4e-0000-4000-8000-000000000c01)'
    $true
}
'@ | Set-Content (Join-Path $folder 'Test.CONTOSO.0.ps1')
        "Family.`n`n<!--- Results --->`n%TestResult%" | Set-Content (Join-Path $folder 'Test.CONTOSO.0.md')
        $whole = Invoke-CheckpointRun -Folder $folder
        $null = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.0.i2'
        $run = Invoke-CheckpointRun -Folder $folder
        $run.Ran | Should -Contain 'CONTOSO.0.i2'
        $run.Ran | Should -Not -Contain 'CONTOSO.0.i1'
        $run.Results.Attachments.Name | Sort-Object | Should -Be 'Notes i1', 'Notes i2'
        $run.Results.AffectedObjects | Should -Not -BeNullOrEmpty
        ($run.Results.AffectedObjects | ConvertTo-Json -Depth 6) | Should -Be ($whole.Results.AffectedObjects | ConvertTo-Json -Depth 6)
        $run.Results.AffectedObjects.Facts.Name | Should -Be 'From i1', 'From i2'
    }

    It 'Writes no access token to the file' {
        New-CheckpointTest -Folder $folder -Id 'CONTOSO.2' -Body 'Add-MtTestResultDetail -Result ("Bearer eyJ" + ("a" * 20) + "." + ("b" * 20) + "." + ("c" * 20)); $false'
        $null = Invoke-CheckpointRun -Folder $folder -StopAfter 'CONTOSO.4'
        $text = Get-Content "$folder.checkpoint" -Raw
        $text | Should -Match 'redacted token'
        $text | Should -Not -Match 'eyJa'
    }

    It 'Is not used with -RedactUserIdentity' {
        $run = Invoke-CheckpointRun -Folder $folder -Extra @{ RedactUserIdentity = 'HtmlOnly' }
        $run.Warnings -join "`n" | Should -Match '-CheckpointPath is not used with -RedactUserIdentity'
        "$folder.checkpoint" | Should -Not -Exist
    }
}

Describe 'Open-MtCheckpoint' {
    BeforeEach {
        $file = Join-Path $TestDrive "$([guid]::NewGuid())/a.checkpoint"
        $open = { param($path, $fingerprint = 'f1', $kind = 'backup') & (Get-Module Maester) { param($p, $f, $k) Open-MtCheckpoint -Path $p -Fingerprint $f -Kind $k } $path $fingerprint $kind }
        $add = { param($checkpoint, $id, $value) & (Get-Module Maester) { param($c, $i, $v) Add-MtCheckpointItem -Checkpoint $c -Id $i -Value $v } $checkpoint $id $value }
        $first = & $open $file
        & $add $first 'a' @{ Text = "line one`nline two é"; Date = '2026-01-01T00:00:00Z'; List = @('one') }
        & $add $first 'b' @{ Text = 'b' }
        $first.Stream.Dispose()
    }

    It 'Gives back the values as they were' {
        $second = & $open $file
        $second.Stream.Dispose()
        $second.Continued | Should -BeTrue
        $second.Items['a'].Text | Should -BeExactly "line one`nline two é"
        $second.Items['a'].Date | Should -BeOfType [string]
        @($second.Items['a'].List) | Should -HaveCount 1
    }

    It 'Ignores a last line that was cut off, and goes on after it' {
        $bytes = [System.IO.File]::ReadAllBytes($file)
        [System.IO.File]::WriteAllBytes($file, $bytes[0..($bytes.Length - 20)])
        $second = & $open $file
        $second.Items.Keys | Should -Be 'a'
        & $add $second 'c' @{ Text = 'c' }
        $second.Stream.Dispose()
        $third = & $open $file
        $third.Stream.Dispose()
        $third.Items.Keys | Should -Be 'a', 'c'
        $third.ContinuedAt | Should -HaveCount 2
    }

    It 'Starts again for another fingerprint, another kind and an old file' {
        $second = & $open $file 'f2'
        $second.Stream.Dispose()
        $second.Continued | Should -BeFalse
        $second.Reason | Should -Match 'changed'
        $third = & $open $file 'f2' 'run'
        $third.Stream.Dispose()
        $third.Reason | Should -Match 'belongs to a backup'
        (Get-Content $file -Raw) -replace '"startedAt":"[^"]+"', '"startedAt":"2020-01-01T00:00:00Z"' | Set-Content $file -NoNewline
        $fourth = & $open $file 'f2' 'run'
        $fourth.Stream.Dispose()
        $fourth.Reason | Should -Match '24 hours'
    }

    It 'Leaves a file that is not a checkpoint alone' {
        Set-Content $file 'My notes'
        { & $open $file } | Should -Throw '*not a checkpoint*'
        Get-Content $file | Should -Be 'My notes'
        Set-Content $file '{"v":1,"notes":"keep me"}'
        { & $open $file } | Should -Throw '*not a checkpoint*'
        Get-Content $file | Should -Be '{"v":1,"notes":"keep me"}'
    }

    It 'Refuses a file that another run has open' {
        $second = & $open $file
        { & $open $file } | Should -Throw
        $second.Stream.Dispose()
    }

    It 'Is readable by its owner only' -Skip:$IsWindows {
        [string][System.IO.File]::GetUnixFileMode($file) | Should -Be 'UserWrite, UserRead'
        foreach ($text in '', [System.IO.File]::ReadAllText($file)) {
            [System.IO.File]::WriteAllText($file, $text)
            [System.IO.File]::SetUnixFileMode($file, 'UserRead, UserWrite, GroupRead, OtherRead')
            (& $open $file).Stream.Dispose()
            [string][System.IO.File]::GetUnixFileMode($file) | Should -Be 'UserWrite, UserRead' -Because 'a file that was there is restricted too'
        }
    }
}
