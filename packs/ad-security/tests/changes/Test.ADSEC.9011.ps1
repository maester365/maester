function Test-MtAdsecHiddenCharacterName {
    <#
    .SYNOPSIS
    Lists users, groups and computers whose names contain invisible or unusual space characters.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9011',
        Title        = 'Account and group names should not contain hidden characters',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1036'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'ChangeDetection')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    try {
        $entries = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(|(objectCategory=person)(objectCategory=group)(objectCategory=computer))' -Attributes 'name', 'sAMAccountName', 'displayName', 'userPrincipalName', 'servicePrincipalName')
    } catch {
        return (Complete-AdsecInvestigate -Reason 'Users, groups and computers could not be searched.')
    }
    $rows = foreach ($entry in $entries) {
        $found = [System.Collections.Generic.SortedSet[string]]::new()
        $where = [System.Collections.Generic.List[string]]::new()
        foreach ($attribute in 'name', 'sAMAccountName', 'displayName', 'userPrincipalName', 'servicePrincipalName') {
            $characters = @(foreach ($value in @($entry.$attribute | Where-Object { $_ })) { Get-AdsecHiddenCharacter -Text ([string]$value) })
            if ($characters.Count -eq 0) { continue }
            $where.Add($attribute)
            foreach ($character in $characters) { [void]$found.Add($character) }
        }
        if ($found.Count -eq 0) { continue }
        [pscustomobject]@{
            _Ids                 = @($entry.DistinguishedName, [string]$entry.sAMAccountName)
            Object               = ConvertTo-AdsecVisibleText -Text ([string]$(if ($entry.sAMAccountName) { $entry.sAMAccountName } else { $entry.name }))
            'In attributes'      = $where -join ', '
            Characters           = @($found) -join ', '
            'Distinguished name' = ConvertTo-AdsecVisibleText -Text $entry.DistinguishedName
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9011' -Rows $rows `
        -PassSummary "Well done. None of the $($entries.Count) users, groups and computers has hidden characters in its names." `
        -FailSummary '{0} object(s) have invisible or unusual space characters in their names, which can make them look like other objects.')
}
