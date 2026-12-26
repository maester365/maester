function Enter-MtBackupStoreLock {
    <#
    .SYNOPSIS
    Internal: Takes the store's lock for a tenant, so two runs never write the same tenant's snapshot at once.

    .DESCRIPTION
    The seam to store.AcquireLock(string tenantId). Returns an IDisposable: dispose it (in a finally block) to
    release the lock. Throws when another run holds the lock.

    .EXAMPLE
    $lock = Enter-MtBackupStoreLock -Store $store -TenantId $tenantId; try { ... } finally { $lock.Dispose() }

    Holds the tenant's lock while the snapshot is written.
    #>
    [CmdletBinding()]
    [OutputType([System.IDisposable])]
    param(
        # The store, from Get-MtBackupStore.
        [Parameter(Mandatory)]
        [object] $Store,

        # The tenant the snapshot is for.
        [Parameter(Mandatory)]
        [string] $TenantId
    )

    return $Store.AcquireLock($TenantId)
}
