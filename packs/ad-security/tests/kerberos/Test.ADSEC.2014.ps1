function Test-MtAdsecDuplicateSpn {
    <#
    .SYNOPSIS
    Lists service principal names held by more than one object in the domain.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2014',
        Title        = 'No service principal name should be held by more than one account',
        Product      = 'ad',
        Feature      = 'service-principal-names',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1558'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Kerberos')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    try {
        $entries = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(servicePrincipalName=*)' -Attributes 'servicePrincipalName', 'sAMAccountName', 'objectSid', 'objectClass')
    } catch {
        return (Complete-AdsecInvestigate -Reason 'Accounts with service principal names could not be searched for.')
    }
    $holders = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[object]]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $entries) {
        foreach ($spn in @($entry.servicePrincipalName | Where-Object { $_ } | Select-Object -Unique)) {
            if (-not $holders.ContainsKey($spn)) { $holders[$spn] = [System.Collections.Generic.List[object]]::new() }
            $holders[$spn].Add($entry)
        }
    }
    $rows = foreach ($spn in $holders.Keys) {
        $accounts = @($holders[$spn])
        if ($accounts.Count -lt 2) { continue }
        [pscustomobject]@{
            _Ids                   = @($spn) + @($accounts | ForEach-Object { $_.DistinguishedName; $_.sAMAccountName })
            'Service principal name' = $spn
            Accounts               = Format-AdsecList -Value @($accounts | ForEach-Object { if ($_.sAMAccountName) { $_.sAMAccountName } else { $_.DistinguishedName } }) -Max 10
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.2014' -Rows $rows `
        -PassSummary "Well done. No service principal name is held by more than one of the $($entries.Count) object(s) that have one." `
        -FailSummary '{0} service principal name(s) are held by more than one account in this domain.' `
        -Note 'Only the connected domain is searched; duplicates across domains of the forest are not seen.')
}
