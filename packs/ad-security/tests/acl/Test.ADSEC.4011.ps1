function Test-MtAdsecLapsPasswordReaders {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that can read the clear-text LAPS password of computers.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4011',
        Title        = 'Only intended principals should be able to read LAPS passwords',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Computer',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1552'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
        Tag          = ('ADSEC', 'Permissions')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $expiry = [ordered]@{ 'ms-Mcs-AdmPwd' = 'ms-Mcs-AdmPwdExpirationTime'; 'msLAPS-Password' = 'msLAPS-PasswordExpirationTime' }
    $map = Get-AdsecSchemaGuidMap
    $attributes = @($expiry.Keys | Where-Object { $map -and $map.ByName.ContainsKey($_) })
    if ($attributes.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.4011' -Rows @() -PassSummary 'Neither legacy LAPS nor Windows LAPS (clear-text password) is in the schema.' -FailSummary 'Not applicable.')
    }
    $filter = '(&(objectCategory=computer)(|' + (($attributes | ForEach-Object { "($($expiry[$_])=*)" }) -join '') + '))'
    $readers = @{}
    $computers = 0
    $unread = 0
    foreach ($computer in Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $filter -Attributes 'sAMAccountName', 'nTSecurityDescriptor' -SecurityDescriptor) {
        $computers++
        if ($null -eq $computer.nTSecurityDescriptor) { $unread++; continue }
        $descriptor = Get-AdsecSecurityDescriptor -Bytes ([byte[]]$computer.nTSecurityDescriptor)
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $descriptor -Privileged $privileged -RightParameters @{ Property = @(); ExtendedRight = $attributes } -IncludeOwner) {
            # Reading a confidential attribute needs control access on it (or full control). An owner, usually the
            # user who joined the computer, can grant itself that access.
            $read = @($grant.Rights | Where-Object { $_ -eq 'GenericAll' -or $_ -like 'ControlAccess*' -or $_ -like 'Owner*' })
            if ($read.Count -eq 0) { continue }
            if (-not $readers.ContainsKey($grant.Sid)) { $readers[$grant.Sid] = [pscustomobject]@{ Computers = [System.Collections.Generic.List[string]]::new(); Rights = [System.Collections.Generic.SortedSet[string]]::new() } }
            $readers[$grant.Sid].Computers.Add([string]$computer.sAMAccountName)
            foreach ($right in $read) { [void]$readers[$grant.Sid].Rights.Add($right) }
        }
    }
    if ($computers -gt 0 -and $unread -eq $computers) { return (Complete-AdsecInvestigate -Reason 'The permissions of the computers that have a LAPS password could not be read.') }
    $rows = foreach ($sid in $readers.Keys) {
        [pscustomobject]@{
            _Ids        = @($sid, (Resolve-AdsecSid -Sid $sid))
            Principal   = Get-AdsecPrincipalLabel -Sid $sid
            Computers   = $readers[$sid].Computers.Count
            Examples    = Format-AdsecList -Value $readers[$sid].Computers -Max 3
            Rights      = @($readers[$sid].Rights) -join ', '
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.4011' -Rows $rows `
        -PassSummary "Well done. Only Tier 0 principals can read the LAPS passwords of the $computers computer(s) that have one." `
        -FailSummary "{0} principal(s) outside Tier 0 can read the local administrator password of some of the $computers computer(s) with a LAPS password. Confirm each is intended.")
}
