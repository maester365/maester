function Test-MtAdsecAdminSdHolderBlocksInherit {
    <#
    .SYNOPSIS
    Checks that permission inheritance is turned off on the AdminSDHolder object.
    #>
    [MaesterTest(
        Id           = 'ADSEC.4003',
        Title        = 'AdminSDHolder should not inherit permissions',
        Product      = 'ad',
        Feature      = 'permissions',
        Area         = 'privileged-access',
        ResourceType = 'Permission',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Low',
        Mitre        = ('T1222.001'),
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

    $dn = "CN=AdminSDHolder,CN=System,$($context.DefaultNamingContext)"
    $descriptor = try { Get-AdsecSecurityDescriptor -DistinguishedName $dn } catch { $null }
    if ($null -eq $descriptor) { return (Complete-AdsecInvestigate -Reason "The permissions of $dn could not be read.") }
    $rows = if (-not $descriptor.Protected) {
        $inherited = @($descriptor.Aces | Where-Object IsInherited).Count
        [pscustomobject]@{ Object = 'AdminSDHolder'; Inheritance = 'On'; 'Inherited entries' = $inherited; 'Distinguished name' = $dn }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.4003' -Rows $rows `
        -PassSummary 'Well done. AdminSDHolder does not inherit permissions from its parent container.' `
        -FailSummary 'AdminSDHolder inherits permissions from CN=System, so they spread to every privileged account and group.')
}
