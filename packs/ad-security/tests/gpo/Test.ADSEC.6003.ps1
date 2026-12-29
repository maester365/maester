function Test-MtAdsecGpoOwner {
    <#
    .SYNOPSIS
    Lists Group Policy objects whose owner is outside Tier 0.
    #>
    [MaesterTest(
        Id           = 'ADSEC.6003',
        Title        = 'Group Policy objects should be owned by Tier 0 principals',
        Product      = 'ad',
        Feature      = 'group-policy',
        Area         = 'privileged-access',
        ResourceType = 'GroupPolicy',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1484.001'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
        Tag          = ('ADSEC', 'GroupPolicy')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $policies = @(Invoke-AdsecLdapSearch -BaseDN "CN=Policies,CN=System,$($context.DefaultNamingContext)" -Scope OneLevel -Filter '(objectClass=groupPolicyContainer)' -Attributes 'displayName', 'cn', 'nTSecurityDescriptor' -SecurityDescriptor)
    if ($policies.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No Group Policy object could be read from the domain.') }
    $critical = Get-AdsecCriticalGpoLink
    $unread = 0
    $rows = foreach ($gpo in $policies) {
        if ($null -eq $gpo.nTSecurityDescriptor) { $unread++; continue }
        $owner = (Get-AdsecSecurityDescriptor -Bytes ([byte[]]$gpo.nTSecurityDescriptor)).Owner
        if ($null -eq $owner) { $unread++; continue }
        $sid = $owner.ToString()
        if (Test-AdsecPrivilegedSid -Sid $sid -Privileged $privileged -AsTrustee) { continue }
        [pscustomobject]@{
            _Ids        = @($gpo.DistinguishedName, [string]$gpo.cn, [string]$gpo.displayName, $sid, (Resolve-AdsecSid -Sid $sid))
            GPO         = $gpo.displayName
            Owner       = Get-AdsecPrincipalLabel -Sid $sid
            'Linked to' = $critical[([string]$gpo.cn).ToLowerInvariant()]
            GUID        = $gpo.cn
        }
    }
    if ($unread -eq $policies.Count) { return (Complete-AdsecInvestigate -Reason 'The owners of the Group Policy objects could not be read.') }
    return (Complete-AdsecCheck -TestId 'ADSEC.6003' -Rows $rows `
        -PassSummary "Well done. All $($policies.Count) Group Policy objects are owned by Tier 0 principals." `
        -FailSummary '{0} Group Policy object(s) are owned by a principal outside Tier 0, which can change their permissions and then edit them.')
}
