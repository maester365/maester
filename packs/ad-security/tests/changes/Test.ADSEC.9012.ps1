function Test-MtAdsecLookAlikeName {
    <#
    .SYNOPSIS
    Lists users, groups and computers whose sAMAccountName looks identical to another one once hidden characters and look-alike letters are ignored.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9012',
        Title        = 'No two accounts or groups should have names that look the same',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Medium',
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
        $entries = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(|(objectCategory=person)(objectCategory=group)(objectCategory=computer))' -Attributes 'sAMAccountName', 'objectClass')
    } catch {
        return (Complete-AdsecInvestigate -Reason 'Users, groups and computers could not be searched.')
    }
    $bySkeleton = @{}
    foreach ($entry in $entries) {
        if (-not $entry.sAMAccountName) { continue }
        $skeleton = ConvertTo-AdsecNameSkeleton -Text ([string]$entry.sAMAccountName)
        if (-not $bySkeleton.ContainsKey($skeleton)) { $bySkeleton[$skeleton] = [System.Collections.Generic.List[object]]::new() }
        $bySkeleton[$skeleton].Add($entry)
    }
    $rows = foreach ($skeleton in $bySkeleton.Keys) {
        $group = $bySkeleton[$skeleton]
        if ($group.Count -lt 2) { continue }
        foreach ($entry in $group) {
            $others = @($group | Where-Object { $_.DistinguishedName -ne $entry.DistinguishedName } | ForEach-Object { ConvertTo-AdsecVisibleText -Text ([string]$_.sAMAccountName) })
            [pscustomobject]@{
                _Ids                 = @($entry.DistinguishedName, [string]$entry.sAMAccountName)
                Account              = ConvertTo-AdsecVisibleText -Text ([string]$entry.sAMAccountName)
                Type                 = [string]@($entry.objectClass)[-1]
                'Looks like'         = Format-AdsecList -Value $others -Max 3
                'Distinguished name' = ConvertTo-AdsecVisibleText -Text $entry.DistinguishedName
            }
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9012' -Rows $rows `
        -PassSummary "Well done. No two of the $($entries.Count) users, groups and computers have names that look the same." `
        -FailSummary '{0} account(s) or group(s) have a name that looks the same as another one.')
}
