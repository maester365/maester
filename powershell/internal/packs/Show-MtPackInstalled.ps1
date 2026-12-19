function Show-MtPackInstalled {
    <#
    .SYNOPSIS
    Writes a short message after Install-MtPack: what was installed, the command to run it and, for a public
    pack, its page on packs.maester.cloud, which says how to connect, run and configure it.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The message is written for a person at the console.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [pscustomobject] $Entry,
        [Parameter()] [AllowEmptyString()] [AllowNull()] [string] $LockPath,
        [Parameter()] [AllowEmptyString()] [AllowNull()] [string] $ConfigPath
    )

    $console = Get-MtConsoleMode
    $style = { param($text, $s) Format-MtConsoleText $text -Style $s -Console $console }
    $code = ConvertTo-MtPackSafeText -Text ([string]$Entry.Code) -MaxLength 30
    $tick = if ($console.Unicode) { '✓' } else { '+' }
    $tests = @($Entry.Tests).Count
    $here = (Get-Location).Path
    $shown = { param($path) if (-not $path) { return $null }; $relative = [System.IO.Path]::GetRelativePath($here, $path); if ($relative.StartsWith('..')) { $path } else { "./$relative" } }

    Write-Host ''
    Write-Host "  $(& $style $tick 'Passed') Installed $(& $style $code 'Accent') v$($Entry.Version)$(if ($tests) { " with $tests $(if ($tests -eq 1) { 'test' } else { 'tests' })" })."
    foreach ($service in @($Entry.Services | Where-Object { $_ })) {
        Write-Host "    Connect it with $(& $style "Connect-Maester -Service $(ConvertTo-MtPackSafeText -Text $service -MaxLength 60)" 'Accent')"
    }
    Write-Host "    Run it with $(& $style "Invoke-Maester -Pack $code" 'Accent')"
    # A public pack has a page on the Maester Packs site with how to connect it, run it and set it up.
    if ($Entry.PSObject.Properties['Public'] -and $Entry.Public -and $code) {
        $page = "https://packs.maester.cloud/p/$($code.ToLowerInvariant())"
        Write-Host "    See $(& $style $page 'Accent') for how to connect, run and configure it."
    }
    # The lock file and the config are what a team commits, so say where they are, quietly. A pack that ships with
    # Maester is only pinned in the lock file: Install-MtPack adds no Packs entry to the config for it.
    $builtIn = $Entry.PSObject.Properties['Source'] -and $Entry.Source -eq 'builtin'
    $recorded = @($(if (-not $builtIn) { & $shown $ConfigPath }); & $shown $LockPath) | Where-Object { $_ }
    if ($recorded) { Write-Host (& $style "    Saved in $($recorded -join ' and ')" 'Dim') }
    Write-Host ''
}
