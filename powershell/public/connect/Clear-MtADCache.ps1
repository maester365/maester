function Clear-MtADCache {
    <#
    .SYNOPSIS
    Resets the local cache of Active Directory data. Use this if you need to force a refresh of the cache in the current session.

    .DESCRIPTION
    By default all Active Directory data is cached and re-used for the duration of the session.

    Use this function to clear the cache and force a refresh of the data from Active Directory.

    .PARAMETER Categories
    An array of cache categories to clear. Valid values are: Domain, FineGrainedPasswordPolicies, Forest, Computers, Users, Groups, ServiceAccounts, DomainControllers, ReplicationSites, Subnets, OptionalFeatures, ReplicationConnections, ReplicationPartitions, DfsrSubscriptions, Trusts, OrganizationalUnits, SmbConfigurations, DNS, Configuration, Schema, Printers, DaclEntries, DnsAuthorization.

    .PARAMETER ComputerName
    The name of the computer whose DomainState entries should be cleared for the specified categories. If omitted, all computers are affected for the selected categories.

    .EXAMPLE
    Clear-MtADCache

    This example clears the cache of all Active Directory data.

    .EXAMPLE
    Clear-MtADCache -Categories Domain

    Clears only the Domain category cache entries for all computers.

    .EXAMPLE
    Clear-MtADCache -ComputerName DC01

    Clears only DomainState entries associated with ComputerName DC01 for all categories.

    .LINK
    https://maester.dev/docs/commands/Clear-MtADCache
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification='Setting module level variable')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Scoped cache clearing is performed in a controlled context for tests')]
    [CmdletBinding()]
    param(
        [ValidateSet('Domain','FineGrainedPasswordPolicies','Forest','Computers','Users','Groups','ServiceAccounts','DomainControllers','ReplicationSites','Subnets','OptionalFeatures','ReplicationConnections','ReplicationPartitions','DfsrSubscriptions','Trusts','OrganizationalUnits','SmbConfigurations','DNS','Configuration','Schema','Printers','DaclEntries','DnsAuthorization')][string[]]$Categories,
        [string]$ComputerName
    )

    # Helper to safely remove a key from the AD cache (must be defined before use)
    function Remove-CacheKeyIfPresent {
        param([string]$Key)
        if (($null -ne $__MtSession) -and ($null -ne $__MtSession.ADCache) -and ($__MtSession.ADCache.ContainsKey($Key))) {
            $__MtSession.ADCache.Remove($Key) | Out-Null
        }
    }

    # NOTE: This function now supports scoped cache clearing. If no parameters
    # are provided, we preserve the original behavior (clear all AD caches).
    # When -Categories and/or -ComputerName are provided, we clear only the
    # targeted domain-state cache entries as described in Issue #2155.

    # When called with no parameters, keep legacy behavior
    if (-not $Categories -and -not $ComputerName) {
        Write-Verbose -Message "Clearing the results cached from Active Directory in this session"

        $__MtSession.ADCache = @{}
        $__MtSession.ADCollectionTime = $null
        # Clear the group member cache as part of a full AD cache reset
        $script:__MtLdapGroupMemberCache = @{}
        return
    }

    # If ComputerName is provided without any Categories, perform a -ComputerName-only sweep
    if ($ComputerName -and -not $Categories) {
        foreach ($key in @($__MtSession.ADCache.Keys)) {
            if ($key -like "DomainState:*:$ComputerName") {
                Remove-CacheKeyIfPresent -Key $key
            }
        }
        # Remove legacy per-computer aggregate key
        Remove-CacheKeyIfPresent -Key "DomainState:$ComputerName"
        # Also clear the global legacy aggregate key to ensure a clean state when scoped by computer
        Remove-CacheKeyIfPresent -Key 'DomainState'
        # Clear target-scoped Dacls keys for this computer
        foreach ($key in @($__MtSession.ADCache.Keys)) {
            if ($key -like "Dacls:*:$ComputerName") {
                Remove-CacheKeyIfPresent -Key $key
            }
        }
        # Users and Groups for this computer are gone. Group member reads are keyed by the resolved
        # server name, which can differ from ComputerName, so reset all of them.
        Clear-MtLdapGroupMemberCache
        return
    }

    # Categories validation is now handled by [ValidateSet] on the parameter

    # If categories are specified, perform scoped clearing
    if ($Categories) {
        foreach ($cat in $Categories) {
            if ($ComputerName) {
                # Per-cat, per-computer keys (with target suffix)
                foreach ($key in @($__MtSession.ADCache.Keys)) {
                    if ($key -like "DomainState:$($cat):*:$ComputerName") {
                        Remove-CacheKeyIfPresent -Key $key
                    }
                }
                # Also remove the legacy key when ResolvedDomain is absent
                Remove-CacheKeyIfPresent -Key "DomainState:$($cat):$ComputerName"
            }
            else {
                # Global per-category key and all per-computer variants for this category
                Remove-CacheKeyIfPresent -Key "DomainState:$cat"
                foreach ($key in @($__MtSession.ADCache.Keys)) {
                    if ($key -like "DomainState:$($cat):*" ) {
                        Remove-CacheKeyIfPresent -Key $key
                    }
                }
            }
        }

        # Always remove legacy aggregate keys when a scoped clear occurs
        Remove-CacheKeyIfPresent -Key 'DomainState'
        if ($ComputerName) {
            # Remove any legacy aggregate key for the specific computer name to ensure clean state
            Remove-CacheKeyIfPresent -Key "DomainState:$ComputerName"
        }

        # If DaclEntries is among the categories, clear target-scoped Dacls caches
        if ($Categories -contains 'DaclEntries') {
            if ($ComputerName) {
                foreach ($key in @($__MtSession.ADCache.Keys)) {
                    if ($key -like "Dacls:*:$ComputerName") {
                        Remove-CacheKeyIfPresent -Key $key
                    }
                }
            }
            else {
                foreach ($key in @($__MtSession.ADCache.Keys)) {
                    if ($key -like 'Dacls:*') {
                        Remove-CacheKeyIfPresent -Key $key
                    }
                }
            }
        }

        # Group membership is memoized outside ADCache; reset it with the Users or Groups inventory.
        if ($Categories -contains 'Users' -or $Categories -contains 'Groups') {
            Clear-MtLdapGroupMemberCache
        }
    }
    # If we reach here, we have performed the scoped clearing (or none was required).
    # Do not overwrite non-scoped caches here.
}
