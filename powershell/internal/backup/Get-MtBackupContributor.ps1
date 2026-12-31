function Get-MtBackupContributor {
    <#
    .SYNOPSIS
    Internal: The people who wrote, tested live and fixed Maester Backup's restore recipes, most work first.

    .DESCRIPTION
    Reads assets/ConsoleBackupContributors.json, which build/Update-ConsoleContributors.ps1 writes from the credits of
    the restore recipes (https://maester.dev/contributors). Backup-MtTenant shows them: one at a time in the
    dashboard's Backup contributor panel, and the first few in the header of its line-by-line output. Returns nothing
    when the file is missing or cannot be read.

    .EXAMPLE
    Get-MtBackupContributor | Select-Object -First 3

    Returns the three people who did the most for Maester Backup's restores, with Name, GitHub, Recipes, Tested, Fixes
    and Products.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $file = Join-Path $PSScriptRoot '../../assets/ConsoleBackupContributors.json'
    if (-not (Test-Path -LiteralPath $file)) { return }
    try {
        $people = @(Get-Content -LiteralPath $file -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop)
    } catch {
        Write-Verbose "The list of backup contributors could not be read: $($_.Exception.Message)"
        return
    }
    # Only a GitHub login goes into a line or a link.
    $people | Where-Object { $_ -and [string]$_.GitHub -match '^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$' }
}
