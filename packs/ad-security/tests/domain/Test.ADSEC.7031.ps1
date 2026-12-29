function Test-MtAdsecLapsCoverage {
    <#
    .SYNOPSIS
    Checks that LAPS is in the schema, and lists active Windows computers (not domain controllers) with no LAPS password in Active Directory or one long past its expiry.
    #>
    [MaesterTest(
        Id           = 'ADSEC.7031',
        Title        = 'Every active Windows computer should have a current LAPS password',
        Product      = 'ad',
        Feature      = 'computers',
        Area         = 'privileged-access',
        ResourceType = 'Computer',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'High',
        Mitre        = ('T1078.003'),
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

    try {
        $schema = @(Invoke-AdsecLdapSearch -BaseDN $context.SchemaNamingContext -Scope OneLevel -Filter '(|(lDAPDisplayName=ms-Mcs-AdmPwdExpirationTime)(lDAPDisplayName=msLAPS-PasswordExpirationTime))' -Attributes 'lDAPDisplayName')
    } catch {
        return (Complete-AdsecInvestigate -Reason "The schema could not be read: $($_.Exception.Message)")
    }
    $expiryAttributes = @($schema | ForEach-Object { [string]$_.lDAPDisplayName })
    if ($expiryAttributes.Count -eq 0) {
        $row = [pscustomobject]@{ Computer = '(schema)'; Problem = 'Neither Windows LAPS nor legacy LAPS is in the schema, so no computer can keep a managed local administrator password in Active Directory.'; 'Last sign-in' = '' }
        return (Complete-AdsecCheck -TestId 'ADSEC.7031' -Rows @($row) -PassSummary 'Not applicable.' -FailSummary 'LAPS is not deployed: the schema has no LAPS attributes.')
    }
    $days = Get-AdsecSettingNumber -Name 'ADSEC.InactiveDays' -Default 45
    $filter = '(&(objectCategory=computer)(operatingSystem=Windows*)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(!(userAccountControl:1.2.840.113556.1.4.803:=8192))(!(userAccountControl:1.2.840.113556.1.4.803:=67108864)))'
    try {
        $computers = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes (@('sAMAccountName', 'objectSid', 'userAccountControl', 'operatingSystem', 'lastLogonTimestamp') + $expiryAttributes))
    } catch {
        return (Complete-AdsecInvestigate -Reason "Computer accounts could not be read: $($_.Exception.Message)")
    }
    $inactive = 0
    $managed = 0
    $rows = foreach ($computer in $computers) {
        $lastLogon = ConvertFrom-AdsecFileTime -Value $computer.lastLogonTimestamp
        $age = Get-AdsecAgeDays -Date $lastLogon
        if ($null -eq $age -or $age -gt $days) { $inactive++; continue }
        $expiry = @($expiryAttributes | ForEach-Object { ConvertFrom-AdsecFileTime -Value $computer.$_ } | Where-Object { $_ }) | Sort-Object -Descending | Select-Object -First 1
        $problem = if ($null -eq $expiry) { 'No LAPS password is stored in Active Directory.' }
        else {
            $managed++
            if ($expiry -lt [datetime]::UtcNow.AddDays(-7)) { "The LAPS password expired on $(Format-AdsecDate -Date $expiry) and has not been changed since." }
        }
        if ($problem) { New-AdsecAccountRow -Entry $computer -Label 'Computer' -Column ([ordered]@{ Problem = $problem; 'Last sign-in' = Format-AdsecDate -Date $lastLogon }) }
    }
    $notes = @(
        if ($inactive -gt 0) { "$inactive computer(s) that have not signed in within $days days (ADSEC.InactiveDays) were left out." }
        if ($computers.Count -gt 0 -and $managed -eq 0) { 'No computer has a LAPS password in Active Directory. If Windows LAPS backs passwords up to Microsoft Entra ID instead, this check does not apply: exclude it.' }
    )
    return (Complete-AdsecCheck -TestId 'ADSEC.7031' -Rows $rows -Note ($notes -join ' ') `
        -PassSummary 'Well done. Every active Windows computer has a current LAPS password.' `
        -FailSummary '{0} active Windows computer(s) have no current LAPS password.')
}
