function Get-MtCheckpointFingerprint {
    <#
    .SYNOPSIS
    Internal: Returns a hash of what a run or a backup depends on, so a checkpoint is used only by the same one.

    .DESCRIPTION
    The version of Maester, the tenant and the account or app of the Microsoft Graph connection are always part of it:
    another account can see other things.

    .EXAMPLE
    Get-MtCheckpointFingerprint -Value $selection

    Returns the fingerprint of a backup with that selection.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The options of the run.
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $Value
    )

    $context = Get-MgContext
    $text = ConvertTo-Json -Depth 10 -Compress -WarningAction SilentlyContinue -InputObject ([ordered]@{
            version = [string](Get-MtModuleVersion)
            tenant = [string]$context.TenantId; account = [string]$context.Account; client = [string]$context.ClientId
            value = $Value
        })
    [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant()
}
