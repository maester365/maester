function Test-MtAdsecReviewGroupMembers {
    <#
    .SYNOPSIS
    Lists members outside Tier 0 of Group Policy Creator Owners and of the groups named in ADSEC.ReviewGroups.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3021',
        Title        = 'Group Policy Creator Owners and groups chosen for review should contain only Tier 0 principals',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1484.001', 'T1078.002'),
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

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 members cannot be told apart from others.') }
    $groups = [System.Collections.Generic.List[object]]::new()
    $creators = Get-AdsecObjectByRid -Rid 520
    if ($creators) { $groups.Add($creators) }
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($name in @(Get-MtSetting -Name 'ADSEC.ReviewGroups' -Default @()) | Where-Object { $_ }) {
        $name = [string]$name
        $group = if ($name -match '^CN=') {
            Get-AdsecObjectByDn -DistinguishedName $name -Attributes 'sAMAccountName', 'objectSid', 'objectClass'
        } else {
            Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter "(&(objectCategory=group)(sAMAccountName=$(ConvertTo-AdsecLdapFilterValue -Value $name)))" -Attributes 'sAMAccountName', 'objectSid' | Select-Object -First 1
        }
        if ($group) { $groups.Add($group) } else { $missing.Add($name) }
    }
    $rows = foreach ($group in $groups) {
        foreach ($member in Get-AdsecGroupMember -GroupDistinguishedName $group.DistinguishedName -Recurse) {
            if ($member.Sid -and (Test-AdsecPrivilegedSid -Sid $member.Sid -Privileged $privileged -AsTrustee)) { continue }
            New-AdsecAccountRow -Entry $member -Label 'Member' -Column ([ordered]@{
                    Group   = if ($group.sAMAccountName) { [string]$group.sAMAccountName } else { $group.DistinguishedName }
                    Type    = Get-AdsecObjectClass -Entry $member
                    Enabled = if (Test-AdsecUacFlag -Entry $member -Flag 0x2) { 'No' } else { 'Yes' }
                })
        }
    }
    $note = if ($missing.Count -gt 0) { "These groups named in ADSEC.ReviewGroups were not found: $($missing -join ', ')." }
    return (Complete-AdsecCheck -TestId 'ADSEC.3021' -Rows $rows -Note $note `
        -PassSummary "Well done. None of the $($groups.Count) group(s) checked has members outside Tier 0." `
        -FailSummary '{0} membership(s) outside Tier 0 found in Group Policy Creator Owners or the review groups.')
}
