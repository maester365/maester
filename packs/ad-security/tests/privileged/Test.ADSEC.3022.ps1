function Test-MtAdsecPreWindows2000Members {
    <#
    .SYNOPSIS
    Lists members of Pre-Windows 2000 Compatible Access other than Authenticated Users (Everyone and Anonymous Logon are reported by ADSEC.3013).
    #>
    [MaesterTest(
        Id           = 'ADSEC.3022',
        Title        = 'Pre-Windows 2000 Compatible Access should contain only Authenticated Users',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Low',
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

    $group = Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(objectSid=S-1-5-32-554)' -Attributes 'sAMAccountName' | Select-Object -First 1
    if ($null -eq $group) { return (Complete-AdsecInvestigate -Reason 'The Pre-Windows 2000 Compatible Access group could not be read.') }
    $rows = foreach ($member in Get-AdsecGroupMember -GroupDistinguishedName $group.DistinguishedName) {
        # Authenticated Users is the expected member; Everyone and Anonymous Logon are reported by ADSEC.3013.
        if ($member.Sid -in 'S-1-5-11', 'S-1-1-0', 'S-1-5-7') { continue }
        [pscustomobject]@{
            _Ids    = @($member.DistinguishedName, $member.Sid, [string]$member.sAMAccountName)
            Member  = if ($member.sAMAccountName) { [string]$member.sAMAccountName } else { Get-AdsecDnLabel -DistinguishedName $member.DistinguishedName }
            Type    = Get-AdsecObjectClass -Entry $member
            Enabled = if ((Get-AdsecObjectClass -Entry $member) -in 'user', 'computer', 'inetOrgPerson') { if (Test-AdsecUacFlag -Entry $member -Flag 0x2) { 'No' } else { 'Yes' } } else { '' }
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3022' -Rows $rows `
        -PassSummary 'Well done. Pre-Windows 2000 Compatible Access contains no members other than Authenticated Users.' `
        -FailSummary 'Pre-Windows 2000 Compatible Access has {0} extra member(s).')
}
