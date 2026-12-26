function Get-MtBackupServiceName {
    <#
    .SYNOPSIS
    Internal: The name of a backup catalogue service for the console: Entra ID for entra, Global Secure Access for global-secure-access.

    .DESCRIPTION
    The name of the product in Maester's taxonomy (Get-MtProductName); a service the taxonomy has no name for is
    spelled out from its key.

    .EXAMPLE
    Get-MtBackupServiceName -Service 'global-secure-access'

    Returns Global Secure Access.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The service key of a catalogue entry, such as entra.
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Service
    )

    if ([string]::IsNullOrEmpty($Service)) { return 'Other' }
    $name = Get-MtProductName -Product $Service
    if (-not [string]::IsNullOrEmpty($name) -and $name -cne $Service) { return $name }
    (@($Service -split '-' | Where-Object { $_ } | ForEach-Object { $_.Substring(0, 1).ToUpperInvariant() + $_.Substring(1) }) -join ' ')
}
