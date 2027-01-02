Describe 'Status pictures in the Markdown report and the email' {
    BeforeAll {
        Import-Module $PSScriptRoot/../../Maester.psd1 -Force
        . "$PSScriptRoot/../helpers/Use-MtModuleFunction.ps1"
        Use-MtModuleFunction -Name Get-MtMarkdownReport

        $results = [pscustomobject]@{
            TenantName = 'Contoso'
            Tests      = 'Passed', 'Failed', 'Investigate', 'Error', 'Skipped', 'NotRun' | ForEach-Object { [pscustomobject]@{ Name = "Example $_"; Result = $_ } }
        }
        $outputs = @{
            'Markdown report' = Get-MtMarkdownReport -MaesterResults $results
            'email'           = (Send-MtMail -MaesterResults $results -Recipient 'admin@contoso.com' -CreateBodyOnly).message.body.content
        }
    }

    It 'uses the right picture for each status in the <_>, and the website has it' -ForEach 'Markdown report', 'email' {
        $pictures = [regex]::Matches($outputs[$_], 'https://maester\.dev/img/test-result/(pill-\w+\.png)').ForEach({ $_.Groups[1].Value })

        $pictures | Should -Be 'pill-pass.png', 'pill-fail.png', 'pill-investigate.png', 'pill-error.png', 'pill-skipped.png', 'pill-notrun.png'
        $pictures | ForEach-Object { "$PSScriptRoot/../../../website/public/img/test-result/$_" | Should -Exist }
    }
}
