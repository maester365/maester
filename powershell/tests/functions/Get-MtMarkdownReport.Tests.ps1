Describe 'Get-MtMarkdownReport' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Get-MtMarkdownReport

        function New-MarkdownReport([object[]] $Tests, [string] $TenantName = 'Contoso') {
            Get-MtMarkdownReport -MaesterResults ([pscustomobject]@{
                    Tests = $Tests; TenantName = $TenantName; CurrentVersion = '3.1.0'; ExecutedAt = '2027-01-02T10:00:00'
                    TotalCount = 11; PassedCount = 1; FailedCount = 2; InvestigateCount = 3; SkippedCount = 4; NotRunCount = 5
                })
        }
    }

    It 'fills every placeholder of the template' {
        $report = New-MarkdownReport -Tests ([pscustomobject]@{ Name = 'MT.9001: Example'; Result = 'Passed'; Severity = 'High' })

        $report | Should -Not -Match '%\w+%'
        $report | Should -BeLike '*Contoso*2027-01-02T10:00:00*11*1*2*3*4*5*| MT.9001: Example |*### * MT.9001: Example*Maester 3.1.0*'
    }

    It 'keeps <_> as it is in the text of a test' -ForEach @('$_', '$&', '$1', '$$', '$+', '$`', "$'", '%TestDetails%') {
        $text = "before $_ after"
        $report = New-MarkdownReport -TenantName $text -Tests ([pscustomobject]@{
                Name         = "MT.9001: $text"
                Result       = 'Failed'
                ResultDetail = [pscustomobject]@{ TestDescription = "Guide $text"; TestResult = "Result $text" }
            })

        $report.Replace("`r`n", "`n").Contains("**Tenant:** $text`n") | Should -BeTrue
        $report.Contains("| MT.9001: $text |") | Should -BeTrue
        $report.Contains("#### Overview`n`nGuide $text`n`n#### Test Results`n`nResult $text`n`n") | Should -BeTrue
        [regex]::Matches($report, 'Maester Test Results').Count | Should -Be 1
    }

    It 'shows the code of a test without details as it is' {
        $code = 'Get-Mailbox | Where-Object { $_.Name -match "%TestResult%" }'
        $report = New-MarkdownReport -Tests ([pscustomobject]@{ Name = 'Example'; Result = 'Failed'; ScriptBlock = $code })

        $report.Contains("``````ps1`n$code`n``````") | Should -BeTrue
    }
}
