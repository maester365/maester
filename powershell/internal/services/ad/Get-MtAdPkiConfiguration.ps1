function Get-MtAdPkiConfiguration {
    [CmdletBinding()]
    param()

    $state = Get-MtADDomainState -Categories Configuration
    if ($null -eq $state -or $null -eq $state.Configuration) { throw 'Active Directory PKI configuration could not be collected. Verify LDAP read permissions.' }
    foreach ($name in 'EnterpriseCAs', 'CertificateTemplates', 'EnrollmentTemplates') {
        $null = Get-MtPkiProperty $state.Configuration $name
    }
    return $state.Configuration
}
