function Uninstall-MtPack {
    <#
    .SYNOPSIS
    Removes a Maester Pack from maester-packs.lock.json and the Maester config.

    .DESCRIPTION
    The pack and the modules only it needed are removed from the lock file, and its entry from the Packs
    list of maester-config.json, so Invoke-Maester no longer runs it. A pack that another installed pack
    requires is not removed. The files stay in the local pack store, which other projects may share.

    A pack that ships with Maester cannot be uninstalled; turn it off in the config instead, with
    Packs: [{ "Id": "maester.zero-trust-assessment", "Enabled": false }].

    .PARAMETER Id
    The packs to remove, each named by its Id, its code (CNT) or the source it was installed from (owner/repo,
    owner/repo/folder, a github.com URL or a folder), as Install-MtPack takes them.

    .PARAMETER PackLock
    The lock file to change. By default the one beside the Maester config found from the current folder,
    else the user's.

    .EXAMPLE
    Uninstall-MtPack contoso.google-workspace

    Removes the pack from the project.

    .EXAMPLE
    Uninstall-MtPack CNT

    Removes the installed pack whose code is CNT.

    .LINK
    https://maester.dev/docs/commands/Uninstall-MtPack
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string[]] $Id,

        [Parameter()]
        [string] $PackLock
    )

    Write-Verbose "Uninstall-MtPack: Id=$($Id -join ', ')"

    $where = Resolve-MtPackLockPath -PackLock $PackLock -Path (Get-Location).Path
    $lock = Read-MtPackLock -Path $where.LockPath
    $packIds = @(foreach ($name in $Id) {
            $resolved = try { Resolve-MtPackId -Name $name -Lock $lock } catch { Write-Error $_.Exception.Message; continue }
            if ($resolved) { $resolved } else { Write-Error "The pack $name is not installed in '$($where.LockPath)'." }
        }) | Select-Object -Unique
    $pending = [System.Collections.Generic.List[string]]::new()
    foreach ($packId in $packIds) {
        if (Get-MtBuiltInPack | Where-Object Id -EQ $packId) {
            Write-Error "The pack $packId ships with Maester and cannot be uninstalled. To turn it off, add { `"Id`": `"$packId`", `"Enabled`": false } to Packs in maester-config.json."
            continue
        }
        if (-not ($lock.Packs | Where-Object Id -EQ $packId)) { Write-Error "The pack $packId is not installed in '$($where.LockPath)'."; continue }
        $pending.Add($packId)
    }
    # Dependents go first: a pack is removed only when no pack left in the lock requires it, so a pack that is
    # kept (not named, required by one that is kept, or declined at the prompt) keeps what it requires.
    $removed = [System.Collections.Generic.List[string]]::new()
    do {
        $progress = $false
        foreach ($packId in @($pending)) {
            if ($lock.Packs | Where-Object { @($_.Requires) -contains $packId }) { continue }
            $null = $pending.Remove($packId)
            $progress = $true
            # With -WhatIf, ShouldProcess returns $false: plan the removal in memory so the preview shows the
            # whole chain. Nothing is written, because $removed stays empty. A pack declined at -Confirm is kept.
            $confirmed = $PSCmdlet.ShouldProcess($packId, 'Uninstall the pack')
            if (-not $confirmed -and -not $WhatIfPreference) { continue }
            $lock.Packs = @($lock.Packs | Where-Object Id -NE $packId)
            $modules = foreach ($m in $lock.Modules) {
                $m.RequiredBy = @(@($m.RequiredBy) | Where-Object { $_ -ne $packId })
                if ($m.RequiredBy.Count -gt 0) { $m }
            }
            $lock.Modules = @($modules)
            if ($confirmed) { $removed.Add($packId) }
        }
    } while ($progress)
    foreach ($packId in $pending) {
        $dependents = @($lock.Packs | Where-Object { @($_.Requires) -contains $packId } | ForEach-Object Id)
        Write-Error "The pack $packId is required by $($dependents -join ', '); uninstall those first."
    }
    if ($removed.Count -eq 0) { return }
    # Each pack was confirmed above; a second prompt here could keep the lock entry and drop the config entry.
    Write-MtPackLock -Path $where.LockPath -Lock $lock -Confirm:$false
    if ($where.ConfigPath -and (Test-Path -LiteralPath $where.ConfigPath -PathType Leaf)) {
        foreach ($packId in $removed) { Update-MtPackConfig -Path $where.ConfigPath -Id $packId -Remove -Confirm:$false }
    }
}
