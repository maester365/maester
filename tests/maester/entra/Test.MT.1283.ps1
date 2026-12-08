function Test-MT1283 {
    <#
        .SYNOPSIS
            Lists users whose display name is "Unknown" (typically because they have no
            first/last name set), showing their email address since it is the only way
            to identify them.
    #>
    [MaesterTest(
        Id                 = 'MT.1283',
        Title              = 'Should not have users with an "unknown" display name',
        Product            = 'entra',
        Feature            = 'external-identities',
        Area               = 'identity-lifecycle',
        ResourceType       = 'User',
        Severity           = 'Low',
        UserImpact         = 'Low',
        ImplementationCost = 'Low',
        Mitre              = 'None',
        Service            = 'Graph',
        Permission         = ('Graph:Scope:User.Read.All'),
        Lifecycle          = 'Preview',
        Author             = ('rbrayb')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        $unknownUsers = @(Invoke-MtGraphRequest -ApiVersion v1.0 -RelativeUri 'users' `
                -Filter "displayName eq 'Unknown'" `
                -Select 'id,displayName,mail,otherMails,userPrincipalName,userType' `
                -ConsistencyLevel eventual -ErrorAction Stop)
    } catch {
        if ($_.Exception.Message -match '(?i)403|forbidden|authorization') {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }

    if ($unknownUsers.Count -eq 0) {
        $testResultMarkdown = "No users with an unknown display name were found."
    } else {
        $rows = $unknownUsers | ForEach-Object {
            $email = @($_.mail, ($_.otherMails | Select-Object -First 1), $_.userPrincipalName) | Where-Object { $_ } | Select-Object -First 1
            "| $(Get-MtSafeMarkdown $email) | $(Get-MtSafeMarkdown $_.userType) | $(Get-MtSafeMarkdown $_.id) |"
        }
        $testResultMarkdown = "**Users with an unknown display name ($($unknownUsers.Count)):**`n`n" +
            "| Email address | User type | Id |`n| --- | --- | --- |`n" + ($rows -join "`n")
    }

    Add-MtTestResultDetail -Description "Users whose display name is 'Unknown' typically have no first/last name set in the directory, making them hard to identify in audit logs, access reviews, and sign-in reports. Their email address is shown here since it is the only reliable way to identify them." -Result $testResultMarkdown

    return $unknownUsers.Count -eq 0
}
