function Test-MtAdsecSidHistoryPresent {
    <#
    .SYNOPSIS
    Lists SID history values that ADSEC.9006 does not report, as a clean-up list, and marks those from domains no longer trusted.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1021',
        Title        = 'Accounts should not keep SID history',
        Product      = 'ad',
        Feature      = 'users',
        Area         = 'identity-lifecycle',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1134.005'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Accounts')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so the values ADSEC.9006 reports cannot be told apart from the rest.') }
    try {
        $entries = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(sIDHistory=*)' -Attributes 'sAMAccountName', 'sIDHistory', 'objectSid', 'objectClass', 'userAccountControl')
    } catch {
        return (Complete-AdsecInvestigate -Reason 'Accounts with SID history could not be searched for.')
    }
    # Domains this domain trusts, by domain SID.
    $trusted = @{}
    foreach ($trust in Invoke-AdsecLdapSearch -BaseDN "CN=System,$($context.DefaultNamingContext)" -Scope OneLevel -Filter '(objectClass=trustedDomain)' -Attributes 'trustPartner', 'securityIdentifier') {
        $trustSid = ConvertTo-AdsecSid -Value $trust.securityIdentifier
        if ($trustSid) { $trusted[$trustSid.Value] = [string]$trust.trustPartner }
    }
    $domainSid = if ($context.DomainSid) { $context.DomainSid.Value } else { '' }
    $privilegedRids = '498', '500', '502', '512', '516', '518', '519', '521', '526', '527'
    $rows = foreach ($entry in $entries) {
        foreach ($bytes in ConvertTo-AdsecByteArrayList -Value $entry.sIDHistory) {
            $sid = ConvertTo-AdsecSid -Value $bytes
            if ($null -eq $sid) { continue }
            $value = $sid.Value
            $rid = ($value -split '-')[-1]
            # Values ADSEC.9006 reports (privileged, built-in or of this domain) are left to it.
            if ($value -like 'S-1-5-32-*' -or ($value -like 'S-1-5-21-*' -and $rid -in $privilegedRids) -or (Test-AdsecPrivilegedSid -Sid $value -Privileged $privileged) -or ($domainSid -and $value -like "$domainSid-*")) { continue }
            $sourceSid = $value -replace '-\d+$', ''
            New-AdsecAccountRow -Entry $entry -NoDistinguishedName -Column ([ordered]@{
                    'SID in history' = $value
                    'Source domain'  = if ($trusted.ContainsKey($sourceSid)) { "$($trusted[$sourceSid]) (trusted)" } else { 'Not trusted: the history no longer grants access and can be removed' }
                })
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1021' -Rows $rows `
        -PassSummary 'Well done. No account keeps SID history beyond what ADSEC.9006 reports.' `
        -FailSummary '{0} SID history value(s) remain on accounts. Remove them once migrations are complete.')
}
