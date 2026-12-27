function Install-MtAgentSkill {
    <#
    .SYNOPSIS
    Installs the AI agent skills that ship with Maester, so your agent (Claude Code, GitHub Copilot, Codex) can use them.

    .DESCRIPTION
    A skill is a folder with a SKILL.md file that tells an AI agent how to do one job. Maester ships these:

    - maester-restore-recipe: write, test and contribute a restore recipe for a Maester Backup type that has none,
      and generate its mock data with Invoke-MtRestoreEval in a test tenant.

    Install-MtAgentSkill copies them where your agent looks for skills:

    | -Agent  | -Scope User         | -Scope Project    | Read by                                |
    | ------- | ------------------- | ----------------- | -------------------------------------- |
    | Claude  | ~/.claude/skills    | ./.claude/skills  | Claude Code, GitHub Copilot            |
    | Copilot | ~/.copilot/skills   | ./.github/skills  | GitHub Copilot                         |
    | Agents  | ~/.agents/skills    | ./.agents/skills  | GitHub Copilot and other agents        |

    A skill already there is replaced when Maester's copy differs, so run it again after updating Maester.

    .EXAMPLE
    Install-MtAgentSkill

    Installs every Maester skill in ~/.claude/skills, where Claude Code and GitHub Copilot find it.

    .EXAMPLE
    Install-MtAgentSkill -Name maester-restore-recipe -Agent Copilot -Scope Project

    Installs the restore recipe skill in ./.github/skills of the current repository.

    .EXAMPLE
    Install-MtAgentSkill -Path ./my-skills

    Installs the skills in ./my-skills/<name>/SKILL.md.

    .LINK
    https://maester.dev/docs/commands/Install-MtAgentSkill
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Agent')]
    [OutputType([System.IO.FileInfo])]
    param(
        # The skills to install. Defaults to every skill that ships with Maester.
        [Parameter(Position = 0)]
        [ArgumentCompleter({
                param($commandName, $parameterName, $wordToComplete)
                $null = $commandName, $parameterName
                $base = (Get-Module Maester).ModuleBase
                if ($base) { Get-ChildItem -Path (Join-Path $base 'assets/skills') -Directory -ErrorAction SilentlyContinue | Where-Object Name -Like "$wordToComplete*" | ForEach-Object Name }
            })]
        [string[]] $Name,

        # The agent whose skill folder to use.
        [Parameter(ParameterSetName = 'Agent')]
        [ValidateSet('Claude', 'Copilot', 'Agents')]
        [string] $Agent = 'Claude',

        # User installs for every project; Project installs in the current folder's repository.
        [Parameter(ParameterSetName = 'Agent')]
        [ValidateSet('User', 'Project')]
        [string] $Scope = 'User',

        # A folder of skills of your own choosing.
        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [string] $Path
    )

    $source = Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'assets/skills'
    $available = @(Get-ChildItem -Path $source -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') })
    if (-not $Name) { $Name = @($available.Name) }
    foreach ($n in $Name) {
        if ($n -notin $available.Name) { throw "Maester has no skill named '$n'. It ships: $($available.Name -join ', ')." }
    }

    $target = if ($PSCmdlet.ParameterSetName -eq 'Path') {
        $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    } else {
        $folder = switch ($Agent) {
            'Claude' { if ($Scope -eq 'User') { '~/.claude/skills' } else { './.claude/skills' } }
            'Copilot' { if ($Scope -eq 'User') { '~/.copilot/skills' } else { './.github/skills' } }
            'Agents' { if ($Scope -eq 'User') { '~/.agents/skills' } else { './.agents/skills' } }
        }
        if ($Scope -eq 'User') { $folder = $folder.Replace('~', [Environment]::GetFolderPath('UserProfile')) }
        $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($folder)
    }
    Write-Verbose "Installing $($Name -join ', ') in $target."

    foreach ($n in $Name) {
        $from = Join-Path -Path (Join-Path -Path $source -ChildPath $n) -ChildPath 'SKILL.md'
        $folder = Join-Path -Path $target -ChildPath $n
        $to = Join-Path -Path $folder -ChildPath 'SKILL.md'
        $text = [System.IO.File]::ReadAllText($from)
        if ((Test-Path -LiteralPath $to) -and [System.IO.File]::ReadAllText($to) -ceq $text) {
            Write-Verbose "$to is up to date."
            Get-Item -LiteralPath $to
            continue
        }
        if ($PSCmdlet.ShouldProcess($to, "Install the $n skill")) {
            $null = New-Item -Path $folder -ItemType Directory -Force
            [System.IO.File]::WriteAllText($to, $text, [System.Text.UTF8Encoding]::new($false))
            Write-Information "Installed the $n skill: $to" -InformationAction Continue
            Get-Item -LiteralPath $to
        }
    }
}
