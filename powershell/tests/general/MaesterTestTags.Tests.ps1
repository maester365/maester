BeforeDiscovery {
    $repoRoot = (Resolve-Path "$PSScriptRoot/../../..").Path
    $maesterTestsPath = Join-Path $repoRoot 'tests/maester'

    function Get-PesterBlockTag {
        param(
            [Parameter(Mandatory)]
            [System.Management.Automation.Language.CommandAst] $Command
        )

        $commandElements = $Command.CommandElements
        for ($index = 0; $index -lt $commandElements.Count; $index++) {
            $element = $commandElements[$index]
            if ($element -isnot [System.Management.Automation.Language.CommandParameterAst] -or
                $element.ParameterName -notin 'Tag', 'Tags') {
                continue
            }

            for ($tagIndex = $index + 1; $tagIndex -lt $commandElements.Count; $tagIndex++) {
                $tagElement = $commandElements[$tagIndex]
                if ($tagElement -is [System.Management.Automation.Language.CommandParameterAst] -or
                    $tagElement -is [System.Management.Automation.Language.ScriptBlockExpressionAst]) {
                    break
                }

                try {
                    $tagElement.SafeGetValue()
                } catch {
                    # Dynamic tag expressions cannot contain the required static suite tag.
                    continue
                }
            }
        }
    }

    $script:maesterTagTestCases = foreach ($testFile in Get-ChildItem -Path $maesterTestsPath -Filter '*.Tests.ps1' -File -Recurse) {
        $tokens = $null
        $parseErrors = $null
        $testFileContent = [System.IO.File]::ReadAllText($testFile.FullName, [System.Text.Encoding]::UTF8)
        $ast = [System.Management.Automation.Language.Parser]::ParseInput(
            $testFileContent,
            $testFile.FullName,
            [ref] $tokens,
            [ref] $parseErrors
        )

        if ($parseErrors) {
            throw "Failed to parse $($testFile.FullName): $($parseErrors.Message -join '; ')"
        }

        $testCommands = $ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.CommandAst] -and
                $node.GetCommandName() -eq 'It'
            }, $true)

        foreach ($testCommand in $testCommands) {
            $testHeader = $testCommand.CommandElements |
                Where-Object { $_ -isnot [System.Management.Automation.Language.ScriptBlockExpressionAst] } |
                ForEach-Object { $_.Extent.Text }
            $testId = [regex]::Match(($testHeader -join ' '), '(?i)\bMT\.?\d{4,5}(?:\.\d+)*').Value

            if (-not $testId) {
                continue
            }

            $ancestorTags = @()
            $ancestor = $testCommand.Parent
            while ($null -ne $ancestor) {
                if ($ancestor -is [System.Management.Automation.Language.CommandAst] -and
                    $ancestor.GetCommandName() -in 'Describe', 'Context') {
                    $ancestorTags += Get-PesterBlockTag -Command $ancestor
                }
                $ancestor = $ancestor.Parent
            }

            [pscustomobject]@{
                TestId             = $testId
                RelativePath       = $testFile.FullName.Substring($repoRoot.Length).TrimStart([System.IO.Path]::DirectorySeparatorChar)
                Line               = $testCommand.Extent.StartLineNumber
                HasMaesterSuiteTag = $ancestorTags -contains 'Maester'
            }
        }
    }
}

Describe 'Maester test tags' {
    # The MT tests are declared with [MaesterTest(...)] attributes, so tests/maester contains no
    # Pester Describe blocks and this set is legitimately empty. Pester 6 fails discovery on an
    # empty -ForEach unless it is told that the empty case is expected.
    It '<_.TestId> in <_.RelativePath>:<_.Line> inherits the Maester suite tag' -ForEach $script:maesterTagTestCases -AllowNullOrEmptyForEach {
        $_.HasMaesterSuiteTag | Should -BeTrue -Because 'every MT test must run when Invoke-Maester is filtered with -Tag Maester'
    }
}
