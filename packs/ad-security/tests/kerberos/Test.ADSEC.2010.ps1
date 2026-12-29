function Test-MtAdsecDomainControllerWeakKerberos {
    <#
    .SYNOPSIS
    Lists domain controller accounts whose Kerberos encryption types include DES or RC4.
    #>
    [MaesterTest(
        Id           = 'ADSEC.2010',
        Title        = 'Domain controllers should not allow DES or RC4 for Kerberos',
        Product      = 'ad',
        Feature      = 'domain-controllers',
        Area         = 'authentication',
        ResourceType = 'Computer',
        Severity     = 'Medium',
        UserImpact   = 'Medium',
        ImplementationCost = 'Medium',
        Mitre        = ('T1558'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Kerberos')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $controllers = @(Get-AdsecDomainController)
    if ($controllers.Count -eq 0) { return (Complete-AdsecInvestigate -Reason 'No domain controller computer account could be read.') }
    $rows = foreach ($dc in $controllers | Where-Object { Test-AdsecWeakEncryptionType -Value $_.'msDS-SupportedEncryptionTypes' }) {
        New-AdsecAccountRow -Entry $dc -Label 'Domain controller' -NoDistinguishedName -Column ([ordered]@{
                'Encryption types' = (ConvertFrom-AdsecEncryptionType -Value $dc.'msDS-SupportedEncryptionTypes') -join ', '
                'Operating system' = $dc.operatingSystem
            })
    }
    $unset = @($controllers | Where-Object { $null -eq $_.'msDS-SupportedEncryptionTypes' -or [string]$_.'msDS-SupportedEncryptionTypes' -eq '' })
    $note = if ($unset.Count) { "$($unset.Count) domain controller(s) have no value set, so their Kerberos policy cannot be judged from the directory: " + (Format-AdsecList -Value @($unset.ShortName)) + '.' }
    return (Complete-AdsecCheck -TestId 'ADSEC.2010' -Rows $rows -Note $note `
        -PassSummary 'Well done. No domain controller advertises DES or RC4 for Kerberos.' `
        -FailSummary '{0} domain controller(s) advertise DES or RC4 for Kerberos.')
}
