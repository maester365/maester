function Show-MtBackup {
    <#
    .SYNOPSIS
    Opens a full-screen console browser for the Maester Backup store: browse objects, compare two backups and see an object's history.

    .DESCRIPTION
    Show-MtBackup opens the backups of one tenant in the console, full screen, and returns when you press q. Browsing
    reads the store only; nothing reaches a tenant until you restore something and confirm it.

    It has these screens:

    - Browse: the types of a backup (with their object counts, and the gaps: types that were forbidden, not licensed or
      failed), the objects of the selected type, and the selected object's JSON. Press b to choose another backup.
    - Compare: the objects added, removed and changed between two backups (f and t choose them; by default the backup
      you are browsing and the one before it), and the diff of the selected change, unified or side by side (s).
    - History: the versions of one object (runs of backups in which it did not change), each diffed with the one before,
      and line blame (l): each line of the object with the backup in which it last changed.

    Volatile properties, such as timestamps the service changes on its own, are hidden; press v to show them.

    Restore from any screen: press Space to mark objects (or changes in Compare), p to choose only some of an object's
    properties, and r to restore the marked objects, or the one selected. In Compare, objects go back to how they were
    in the From backup; in History, to the selected version. Maester shows the restore plan (New-MtRestorePlan), and
    writes to the tenant only after you press Enter and then y (Invoke-MtRestore). Sign in with Connect-Maester -Restore
    before you open the browser. For types without a restore recipe, and for objects added after the backup, press a
    for a prompt to paste into your AI coding agent; it is copied to the clipboard where the terminal allows it and
    saved in the store's restores/prompts folder.

    Use the keyboard (arrows or j and k, Tab between panes, / to filter, ? for help) or the mouse (click to select,
    wheel to scroll). It needs an interactive console: in a script or CI job, use Get-MtBackupObject and
    Compare-MtBackup.

    .EXAMPLE
    Show-MtBackup

    Browses the backups in ./maester-backup, of the connected tenant or, when not connected, of the only tenant in the store.

    .EXAMPLE
    Show-MtBackup -Path ~/backups/contoso -TenantId 'fa4efa4e-0000-4000-8000-000000000000'

    Browses the backups of one tenant in a store that holds several.

    .LINK
    https://maester.dev/docs/commands/Show-MtBackup
    #>
    [CmdletBinding()]
    param(
        # The folder of the backup store. Defaults to ./maester-backup.
        [Parameter(Position = 0)]
        [string] $Path = './maester-backup',

        # The tenant whose backups to browse. Defaults to the connected tenant, or the only tenant in the store.
        [Parameter()]
        [string] $TenantId
    )

    $root = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "There is no backup store in '$root'. Run Backup-MtTenant -Path '$Path' to create one."
    }
    Write-Verbose "Opening the backup store in '$root'."
    $store = Get-MtBackupStore -Path $root

    if (-not $TenantId) {
        $tenants = @(Get-MtBackupSnapshot -Store $store | ForEach-Object { if ("$_" -match '_(.+)$') { $Matches[1] } } | Sort-Object -Unique)
        $context = Get-MgContext
        if ($context -and $context.TenantId -and ($tenants -contains [string]$context.TenantId)) {
            $TenantId = [string]$context.TenantId
        } elseif ($tenants.Count -eq 1) {
            $TenantId = $tenants[0]
        } elseif ($tenants.Count -eq 0) {
            throw "The backup store in '$root' has no backups. Run Backup-MtTenant -Path '$Path' to create one."
        } else {
            throw "The backup store in '$root' holds backups of $($tenants.Count) tenants. Choose one with -TenantId: $($tenants -join ', ')."
        }
    }

    $redirected = try { [Console]::IsInputRedirected -or [Console]::IsOutputRedirected } catch { $true }
    if ($Host.Name -ne 'ConsoleHost' -or $redirected -or -not $Host.UI.SupportsVirtualTerminal) {
        throw 'Show-MtBackup needs an interactive console. In a script, read backups with Get-MtBackup, Get-MtBackupObject and Compare-MtBackup.'
    }

    # Show each product by the name the report uses (entra is Entra ID).
    $productNames = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($product in @((Get-MtTaxonomy).Products)) {
        if ($product.Key -and $product.Name) { $productNames[$product.Key] = $product.Name }
    }
    $restoreHost = Get-MtBackupBrowserRestoreHost -Root $root
    Write-Verbose "Browsing the backups of tenant $TenantId."
    [Maester.Engine.Backup.Browser.MtBackupBrowser]::Run($store, $TenantId, $productNames, $restoreHost)
}
