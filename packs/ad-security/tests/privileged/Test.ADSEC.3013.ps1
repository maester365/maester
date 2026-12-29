function Test-MtAdsecPreWindows2000Access {
    <#
    .SYNOPSIS
    Checks that Everyone and ANONYMOUS LOGON are not members of Pre-Windows 2000 Compatible Access.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3013',
        Title        = 'Pre-Windows 2000 Compatible Access should not include Everyone or Anonymous',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'access-control',
        ResourceType = 'Group',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1087.002'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Privileged')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $group = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(objectSid=S-1-5-32-554)' -Attributes 'member' | Select-Object -First 1
    if ($null -eq $group) { return (Complete-AdsecInvestigate -Reason 'The Pre-Windows 2000 Compatible Access group could not be read.') }
    $risky = @{ 'S-1-1-0' = 'Everyone'; 'S-1-5-7' = 'ANONYMOUS LOGON' }
    $rows = foreach ($dn in @($group.member)) {
        if ($dn -match '^CN=(S-1-[\d-]+),' -and $risky.ContainsKey($Matches[1])) {
            [pscustomobject]@{ _Ids = @($dn, $Matches[1]); Member = $risky[$Matches[1]]; SID = $Matches[1] }
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3013' -Rows $rows `
        -PassSummary 'Well done. Everyone and ANONYMOUS LOGON are not members of Pre-Windows 2000 Compatible Access.' `
        -FailSummary 'Pre-Windows 2000 Compatible Access includes {0} identity(ies) that do not need to sign in, so anonymous users may read the directory.')
}
