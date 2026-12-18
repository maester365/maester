function Clear-MtLdapGroupMemberCache {
    <#
    .SYNOPSIS
    Resets the group member reads that Get-MtLdapGroupMember memoizes.

    .DESCRIPTION
    Get-MtLdapGroupMember keys each entry by the server of its connection and the group's
    distinguished name. With -Server, only the entries read from that server are removed;
    without it, all of them. Callers reset the memo whenever they remove or reload Users or
    Groups data, so a refreshed inventory isn't read with an older membership.

    .PARAMETER Server
    The server whose entries are removed, as Get-MtLdapGroupMember records it: the server
    name the connection targets.
    #>
    [CmdletBinding()]
    param(
        [string] $Server
    )

    if ($null -eq $script:__MtLdapGroupMemberCache -or [string]::IsNullOrWhiteSpace($Server)) {
        $script:__MtLdapGroupMemberCache = @{}
        return
    }

    $prefix = "$($Server):"
    foreach ($key in @($script:__MtLdapGroupMemberCache.Keys)) {
        if (([string]$key).StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            $script:__MtLdapGroupMemberCache.Remove($key)
        }
    }
}
