function Clear-MtLdapGroupMemberCache {
    <#
    .SYNOPSIS
    Resets the group member reads that Get-MtLdapGroupMember memoizes.

    .DESCRIPTION
    Callers reset the whole memo whenever they remove or reload Users or Groups data, for any
    server, so a refreshed inventory isn't read with an older membership. The memo is keyed by
    the server name the connection resolved, which can differ from the name the caller passed,
    so it isn't reset per server.
    #>
    [CmdletBinding()]
    param()

    $script:__MtLdapGroupMemberCache = @{}
}
