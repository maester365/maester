function Write-MtBackupAuditState {
    <#
    .SYNOPSIS
    Internal: Saves what Backup-MtAuditHistory has read of a tenant's audit sources (audit/<tenant>/state.json).

    .DESCRIPTION
    Writes the state to a temporary file and moves it over state.json, so a run that is cut off never leaves half a
    state behind.

    .EXAMPLE
    Write-MtBackupAuditState -Root $root -TenantId $tenantId -State $state

    Saves the state.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        # The full path of the store's root folder.
        [Parameter(Mandatory)]
        [string] $Root,

        # The tenant, a GUID.
        [Parameter(Mandatory)]
        [string] $TenantId,

        # The state, from Get-MtBackupAuditState.
        [Parameter(Mandatory)]
        [object] $State
    )

    $folder = Get-MtBackupAuditFolder -Root $Root -TenantId $TenantId
    $file = [System.IO.Path]::Combine($folder, 'state.json')
    if (-not $PSCmdlet.ShouldProcess($file, 'Save the audit history state')) { return }
    $null = [System.IO.Directory]::CreateDirectory($folder)
    $temporary = $file + '.tmp'
    [System.IO.File]::WriteAllText($temporary, (ConvertTo-Json -InputObject $State -Depth 20), [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::Move($temporary, $file, $true)
}
