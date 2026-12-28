function Get-MtServiceCacheKey {
    <#
    .SYNOPSIS
    The session cache key of an Exchange Online, Security & Compliance, Teams or SharePoint Online REST read.

    .DESCRIPTION
    Invoke-MtServiceCommand keeps each read's pages under this key, and a backup's background reads
    (Start-MtBackupServiceRead) put theirs under the same one. It holds the parameters in a fixed order, so the same
    read is cached once. SharePoint commands that read the same resource (Get-PnPTenant, Get-SPOTenant) share one key.
    For Teams the parameters are the ones sent, which are none: -Identity is picked from the cached pages.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('ExchangeOnline', 'SecurityCompliance', 'Teams', 'SharePointOnline')]
        [string] $Service,

        [Parameter(Mandatory)]
        [string] $Command,

        [Parameter()]
        [hashtable] $Parameters = @{}
    )

    if ($Service -eq 'Teams') { $Parameters = @{} }
    $sorted = [ordered]@{}
    foreach ($name in ($Parameters.Keys | Sort-Object)) { $sorted[$name] = $Parameters[$name] }
    $cacheCommand = if ($Service -eq 'SharePointOnline') { Get-MtSpoRestPath -Command $Command } else { $Command }
    '{0}|{1}|{2}' -f $Service, $cacheCommand.ToLowerInvariant(), ($sorted | ConvertTo-Json -Depth 10 -Compress)
}
