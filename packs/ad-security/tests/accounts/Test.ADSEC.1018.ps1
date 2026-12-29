function Test-MtAdsecPsoTarget {
    <#
    .SYNOPSIS
    Lists fine-grained password policies applied to groups or objects through which they do not take effect.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1018',
        Title        = 'Fine-grained password policies should apply to users or global security groups',
        Product      = 'ad',
        Feature      = 'password-policy',
        Area         = 'authentication',
        ResourceType = 'Policy',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1110'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:msDS-PasswordSettings:ReadProperty'),
        Tag          = ('ADSEC', 'Accounts')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $container = "CN=Password Settings Container,CN=System,$($context.DefaultNamingContext)"
    if ($null -eq (Get-AdsecObjectByDn -DistinguishedName $container -Attributes 'cn')) {
        return (Complete-AdsecInvestigate -Reason "The Password Settings Container ($container) could not be read. By default only Domain Admins can read fine-grained password policies.")
    }
    $rows = foreach ($policy in Invoke-AdsecLdapSearch -BaseDN $container -Scope OneLevel -Filter '(objectClass=msDS-PasswordSettings)' -Attributes 'name', 'msDS-PSOAppliesTo') {
        foreach ($dn in @($policy.'msDS-PSOAppliesTo' | Where-Object { $_ })) {
            $target = Get-AdsecObjectByDn -DistinguishedName $dn -Attributes 'objectClass', 'groupType', 'sAMAccountName'
            $class = Get-AdsecObjectClass -Entry $target
            $problem = if ($null -eq $target) { 'The object it applies to could not be read' }
            elseif ($class -eq 'group') {
                $type = [int]$target.groupType
                if ($type -ge 0) { 'Distribution group: the policy does not apply to its members' }
                elseif ($type -band 0x4) { 'Domain local group: the policy does not apply to its members' }
                elseif ($type -band 0x8) { 'Universal group: the policy does not apply to its members' }
            } elseif ($class -notin 'user', 'inetOrgPerson') { "A $class object: policies apply only to users and global security groups" }
            if (-not $problem) { continue }
            [pscustomobject]@{
                _Ids         = @([string]$policy.DistinguishedName, [string]$policy.name, [string]$dn)
                Policy       = [string]$policy.name
                'Applied to' = Get-AdsecDnLabel -DistinguishedName $dn
                Problem      = $problem
                'Target distinguished name' = [string]$dn
            }
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1018' -Rows $rows `
        -PassSummary 'Well done. Every fine-grained password policy applies to users or global security groups.' `
        -FailSummary '{0} fine-grained password policy assignment(s) have no effect, so the accounts they were meant for get a different password policy.')
}
