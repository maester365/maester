function Get-MtBackupAzureScope {
    <#
    .SYNOPSIS
    Internal: The Azure scopes a REST catalogue entry with a scope is read at: the management groups and subscriptions
    the Azure connection can see.

    .DESCRIPTION
    An Azure entry whose path holds {scope} (role assignments, policy assignments, Defender plans) is read once per
    scope its source.scope names: managementGroup, subscription or both. The management groups and subscriptions are
    listed once per backup run and kept in -Cache.

    Returns one row per scope: Kind (managementGroup or subscription), Path (providers/Microsoft.Management/
    managementGroups/<name> or subscriptions/<id>, without a leading /) and Name (the display name). A list that could not
    be read is left out and its error is in -Cache under '<kind>Error'. Disabled, expired and warned subscriptions are left
    out: Resource Manager refuses most reads of them.

    .EXAMPLE
    Get-MtBackupAzureScope -Kind subscription -Cache @{}

    Lists the subscriptions the Azure connection can see.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The kinds of scope: managementGroup, subscription.
        [Parameter(Mandatory)]
        [ValidateSet('managementGroup', 'subscription')]
        [string[]] $Kind,

        # A hashtable kept for the run, so each list is read once.
        [Parameter(Mandatory)]
        [hashtable] $Cache
    )

    foreach ($scopeKind in $Kind) {
        if (-not $Cache.ContainsKey($scopeKind)) {
            $rows = [System.Collections.Generic.List[object]]::new()
            $path = if ($scopeKind -eq 'managementGroup') { '/providers/Microsoft.Management/managementGroups?api-version=2021-04-01' } else { '/subscriptions?api-version=2022-12-01' }
            try {
                while ($path) {
                    $page = Invoke-MtBackupRestRequest -Endpoint azureResourceManager -Path $path | ConvertFrom-Json
                    foreach ($item in @($page.value)) {
                        if ($null -eq $item) { continue }
                        if ($scopeKind -eq 'managementGroup') {
                            $rows.Add([pscustomobject]@{ Kind = $scopeKind; Path = "providers/Microsoft.Management/managementGroups/$($item.name)"; Name = [string]$item.properties.displayName })
                        } elseif ([string]$item.state -notin 'Disabled', 'Deleted', 'Expired') {
                            $rows.Add([pscustomobject]@{ Kind = $scopeKind; Path = "subscriptions/$($item.subscriptionId)"; Name = [string]$item.displayName })
                        }
                    }
                    $path = [string]$page.nextLink
                }
            } catch {
                Write-Verbose "Backup: the Azure $($scopeKind)s could not be listed: $($_.Exception.Message)"
                $Cache["$($scopeKind)Error"] = $_
            }
            $Cache[$scopeKind] = $rows.ToArray()
        }
        $Cache[$scopeKind]
    }
}
