function Test-MtAdsecPrivilegedSidHistory {
    <#
    .SYNOPSIS
    Lists accounts whose sIDHistory holds a privileged SID, a built-in group SID or a SID from the same domain.
    #>
    [MaesterTest(
        Id           = 'ADSEC.9006',
        Title        = 'SID history should not contain privileged SIDs or SIDs of this domain',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'privileged-access',
        ResourceType = 'User',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1134.005'),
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

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $domainSid = if ($context.DomainSid) { $context.DomainSid.Value } else { '' }
    $privilegedRids = '498', '500', '502', '512', '516', '518', '519', '521', '526', '527'
    try {
        $entries = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(sIDHistory=*)' -Attributes 'sAMAccountName', 'sIDHistory', 'objectSid', 'objectClass', 'userAccountControl')
    } catch {
        return (Complete-AdsecInvestigate -Reason 'Accounts with SID history could not be searched for.')
    }
    $rows = foreach ($entry in $entries) {
        foreach ($bytes in ConvertTo-AdsecByteArrayList -Value $entry.sIDHistory) {
            $sid = ConvertTo-AdsecSid -Value $bytes
            if ($null -eq $sid) { continue }
            $value = $sid.Value
            $rid = ($value -split '-')[-1]
            $reason = if ($value -like 'S-1-5-32-*') { 'Built-in group SID' }
            elseif ($value -like 'S-1-5-21-*' -and $rid -in $privilegedRids) { "Privileged RID $rid" }
            elseif (Test-AdsecPrivilegedSid -Sid $value -Privileged $privileged) { 'Tier 0 principal of this domain' }
            elseif ($domainSid -and $value -like "$domainSid-*") { 'SID of this domain' }
            if (-not $reason) { continue }
            New-AdsecAccountRow -Entry $entry -NoDistinguishedName -Column ([ordered]@{ 'SID in history' = $value; Reason = $reason })
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.9006' -Rows $rows `
        -PassSummary "Well done. None of the $($entries.Count) account(s) with SID history holds a privileged SID or a SID of this domain." `
        -FailSummary '{0} SID history value(s) give accounts the rights of a privileged principal or of another account in this domain.')
}
