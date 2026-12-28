# Install-MtAgentSkill: copies the skills that ship in the module where users' agents read them.
BeforeAll {
    Import-Module "$PSScriptRoot/../../Maester.psd1" -Force
    $script:Source = Join-Path -Path (Get-Module Maester).ModuleBase -ChildPath 'assets/skills/maester-restore-recipe/SKILL.md'
}

Describe 'Install-MtAgentSkill' {
    It 'installs every shipped skill in a folder of your choosing' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'skills'
        $files = @(Install-MtAgentSkill -Path $folder -InformationAction SilentlyContinue)
        $files.FullName | Should -Contain (Join-Path -Path $folder -ChildPath 'maester-restore-recipe/SKILL.md')
        Get-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'maester-restore-recipe/SKILL.md') -Raw | Should -BeExactly (Get-Content -LiteralPath $script:Source -Raw)
    }

    It 'installs in the agent folder of the current project' {
        Push-Location $TestDrive
        try {
            $null = Install-MtAgentSkill -Name maester-restore-recipe -Agent Copilot -Scope Project -InformationAction SilentlyContinue
            $null = Install-MtAgentSkill -Name maester-restore-recipe -Agent Agents -Scope Project -InformationAction SilentlyContinue
            $null = Install-MtAgentSkill -Name maester-restore-recipe -Agent Claude -Scope Project -InformationAction SilentlyContinue
        } finally {
            Pop-Location
        }
        Test-Path -LiteralPath (Join-Path -Path $TestDrive -ChildPath '.github/skills/maester-restore-recipe/SKILL.md') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path -Path $TestDrive -ChildPath '.agents/skills/maester-restore-recipe/SKILL.md') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path -Path $TestDrive -ChildPath '.claude/skills/maester-restore-recipe/SKILL.md') | Should -BeTrue
    }

    It 'replaces an older copy and leaves a current one alone' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'update'
        $target = Join-Path -Path $folder -ChildPath 'maester-restore-recipe/SKILL.md'
        $null = New-Item -Path (Split-Path -Path $target) -ItemType Directory -Force
        Set-Content -LiteralPath $target -Value 'old'
        $null = Install-MtAgentSkill -Name maester-restore-recipe -Path $folder -InformationAction SilentlyContinue
        Get-Content -LiteralPath $target -Raw | Should -BeExactly (Get-Content -LiteralPath $script:Source -Raw)
        $before = (Get-Item -LiteralPath $target).LastWriteTimeUtc
        Start-Sleep -Milliseconds 50
        $null = Install-MtAgentSkill -Name maester-restore-recipe -Path $folder -InformationAction SilentlyContinue
        (Get-Item -LiteralPath $target).LastWriteTimeUtc | Should -Be $before
    }

    It 'refuses a skill Maester does not ship' {
        { Install-MtAgentSkill -Name no-such-skill -Path $TestDrive } | Should -Throw '*no skill named*'
    }

    It 'writes nothing with -WhatIf' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'whatif'
        $null = Install-MtAgentSkill -Path $folder -WhatIf
        Test-Path -LiteralPath $folder | Should -BeFalse
    }
}
