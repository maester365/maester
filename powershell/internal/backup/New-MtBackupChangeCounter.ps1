function New-MtBackupChangeCounter {
    <#
    .SYNOPSIS
    Internal: Starts counting the changes of one type against the last snapshot that read it.

    .DESCRIPTION
    Backup-MtTenant creates one counter per type, from Get-MtBackupPreviousType, then passes each object it stores to
    Add-MtBackupTypeChange and ends with Complete-MtBackupTypeChange. The console view and the snapshot summary read
    Added, Changed, Unchanged and Removed from it. Compared is false when there is nothing to compare with, and
    Reason says why (first backup, another scope).

    .EXAMPLE
    $counter = New-MtBackupChangeCounter -Previous (Get-MtBackupPreviousType -Store $store -TenantId $tenantId -Type 'entra/user')

    Starts counting the changes of the users.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object only.')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # From Get-MtBackupPreviousType. Without it nothing is compared.
        [Parameter()]
        [AllowNull()]
        [object] $Previous
    )

    $hashes = if ($Previous) { $Previous.Hashes } else { $null }
    @{
        Previous   = $hashes
        SnapshotId = if ($Previous) { $Previous.SnapshotId } else { $null }
        Compared   = $null -ne $hashes
        Reason     = if ($null -ne $hashes) { $null } elseif ($Previous -and $Previous.Reason) { [string]$Previous.Reason } else { 'first backup' }
        Seen       = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        Objects    = 0
        Added      = 0
        Changed    = 0
        Unchanged  = 0
        Removed    = 0
    }
}
