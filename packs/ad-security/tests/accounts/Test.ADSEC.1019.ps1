function Test-MtAdsecGmsaAdoption {
    <#
    .SYNOPSIS
    Fails when user accounts run services (they have service principal names) and the domain has no enabled group managed service account.
    #>
    [MaesterTest(
        Id           = 'ADSEC.1019',
        Title        = 'Services should run as group managed service accounts',
        Product      = 'ad',
        Feature      = 'account-security',
        Area         = 'authentication',
        ResourceType = 'User',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'High',
        Mitre        = ('T1558.003'),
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

    $gmsaFilter = '(&(objectClass=msDS-GroupManagedServiceAccount)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $gmsaCount = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $gmsaFilter -Attributes 'sAMAccountName').Count
    $userFilter = '(&(objectCategory=person)(objectClass=user)(servicePrincipalName=*)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $services = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter $userFilter -Attributes 'sAMAccountName', 'servicePrincipalName', 'pwdLastSet', 'objectSid')
    if ($gmsaCount -gt 0) {
        $note = if ($services.Count -gt 0) { "$($services.Count) enabled user account(s) still have service principal names; ADSEC.2013 lists them." }
        return (Complete-AdsecCheck -TestId 'ADSEC.1019' -Rows @() -Note $note `
            -PassSummary "Well done. The domain uses group managed service accounts ($gmsaCount enabled)." -FailSummary 'Not applicable.')
    }
    $rows = foreach ($account in $services) {
        New-AdsecAccountRow -Entry $account -Column ([ordered]@{
                'Service principal names' = Format-AdsecList -Value @($account.servicePrincipalName) -Max 3
                'Password last set'       = Format-AdsecDate (ConvertFrom-AdsecFileTime $account.pwdLastSet)
            })
    }
    $note = $null
    if ($services.Count -gt 0) {
        # A gMSA needs a KDS root key in the forest; say so when there is none yet.
        $keys = "CN=Master Root Keys,CN=Group Key Distribution Service,CN=Services,$($context.ConfigurationNamingContext)"
        $container = Invoke-AdsecLdapSearch -BaseDN $keys -Scope Base -Filter '(objectClass=*)' -Attributes 'cn' | Select-Object -First 1
        if ($container) {
            $rootKeys = @(Invoke-AdsecLdapSearch -BaseDN $keys -Scope OneLevel -Filter '(objectClass=msKds-ProvRootKey)' -Attributes 'cn')
            if ($rootKeys.Count -eq 0) { $note = 'The forest has no KDS root key yet. One must be created (Add-KdsRootKey) before the first group managed service account.' }
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.1019' -Rows $rows -Note $note `
        -PassSummary 'No enabled user account has a service principal name, so no service account needs replacing.' `
        -FailSummary 'The domain has no enabled group managed service account, while {0} enabled user account(s) run services with passwords set by people.')
}
