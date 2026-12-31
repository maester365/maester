# Keeps .github/labels.json within GitHub's limits, so build/github/Sync-GitHubLabels.ps1 -Apply can create every
# label: a name of at most 50 characters, a description of at most 100 and a six-digit hex colour.
Describe 'GitHub labels' {
    BeforeDiscovery {
        $file = Join-Path $PSScriptRoot '../../../.github/labels.json'
        $json = Get-Content -Path $file -Raw | ConvertFrom-Json
        $script:Labels = @($json.labels | ForEach-Object { @{ Name = $_.name; Color = $_.color; Description = [string]$_.description } })
    }

    It '<Name> fits GitHub''s label limits' -ForEach $script:Labels {
        $Name.Length | Should -BeLessOrEqual 50
        $Description.Length | Should -BeLessOrEqual 100
        $Color | Should -Match '^[0-9a-fA-F]{6}$'
    }
}
