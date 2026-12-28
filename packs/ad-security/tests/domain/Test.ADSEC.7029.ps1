function Test-MtAdsecWellKnownContainer {
    <#
    .SYNOPSIS
    Checks that every wellKnownObjects and otherWellKnownObjects entry of the domain points to an existing object, and notes redirected Users and Computers containers.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7029',
        Title        = 'Well-known containers should point to objects that exist',
        Product      = 'ad',
        Feature      = 'directory-configuration',
        Area         = 'infrastructure',
        ResourceType = 'Tenant',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Domain')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $domain = Get-AdsecObjectByDn -DistinguishedName $context.DefaultNamingContext -Attributes 'wellKnownObjects', 'otherWellKnownObjects'
    if ($null -eq $domain) { return (Complete-AdsecInvestigate -Reason 'The well-known object lists of the domain could not be read.') }
    $names = @{
        'A9D1CA15768811D1ADED00C04FD8D5CD' = 'Users'; 'AA312825768811D1ADED00C04FD8D5CD' = 'Computers'; 'A361B2FFFFD211D1AA4B00C04FD7D83A' = 'Domain Controllers'
        'AB1D30F3768811D1ADED00C04FD8D5CD' = 'System'; 'AB8153B7768811D1ADED00C04FD8D5CD' = 'LostAndFound'; '2FBAC1870ADE11D297C400C04FD8D5CD' = 'Infrastructure'
        '18E2EA80684F11D2B9AA00C04F79F805' = 'Deleted Objects'; '22B70C67D56E4EFB91E9300FCA3DC1AA' = 'ForeignSecurityPrincipals'; 'F4BE92A4C777485E878E9421D53087DB' = 'Microsoft'
        '09460C08AE1E4A4EA0F64AEE7DAA1E5A' = 'Program Data'; '6227F0AF1FC2410D8E3BB10615BB5B0F' = 'NTDS Quotas'; '1EB93889E40C45DF9F0C64D23BBB6237' = 'Managed Service Accounts'
    }
    $defaults = @{ 'Users' = "CN=Users,$($context.DefaultNamingContext)"; 'Computers' = "CN=Computers,$($context.DefaultNamingContext)" }
    $redirected = [System.Collections.Generic.List[string]]::new()
    $rows = foreach ($value in @($domain.wellKnownObjects) + @($domain.otherWellKnownObjects) | Where-Object { $_ }) {
        if ([string]$value -notmatch '^B:32:([0-9A-Fa-f]{32}):(.+)$') { continue }
        $guid = $Matches[1].ToUpperInvariant()
        $target = $Matches[2]
        $name = if ($names.ContainsKey($guid)) { $names[$guid] } else { "Well-known object $guid" }
        # Deleted Objects cannot be read without the show-deleted control, and is expected to hold deleted objects.
        if ($name -eq 'Deleted Objects') { continue }
        $problem = if ($target -match '(\\0A|\n)DEL:') { 'Points to a deleted object.' }
        elseif ($null -eq (Get-AdsecObjectByDn -DistinguishedName $target)) { 'Points to an object that does not exist or cannot be read.' }
        if ($defaults.ContainsKey($name) -and $target -ine $defaults[$name]) { $redirected.Add("$name to $target") }
        if ($problem) { [pscustomobject]@{ _Ids = @($target, $name); Container = $name; Target = ($target -replace '\n', ' '); Problem = $problem } }
    }
    $note = if ($redirected.Count -gt 0) { "Redirected (as Microsoft recommends, so new objects get Group Policy): $($redirected -join '; '). Make sure only Tier 0 administrators control the target OUs." }
    return (Complete-AdsecCheck -TestId 'ADSEC.7029' -Rows $rows -Note $note `
        -PassSummary 'Well done. Every well-known container points to an object that exists.' `
        -FailSummary '{0} well-known container reference(s) point to a missing or deleted object.')
}
