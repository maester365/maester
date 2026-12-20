function Test-MtAdCertificateTemplateExportableKey {
    <#
    .SYNOPSIS
    Published authentication templates should prevent private-key export.
    .DESCRIPTION
    Published authentication templates disable private-key export.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'AD-PKI-05',
        Title = 'Published authentication templates should prevent private-key export.',
        Product = 'ad',
        Feature = 'certificate-services',
        Area = 'authentication',
        ResourceType = 'CertificateAuthority',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'T1649',
        Control = 'nist-800-53-r5:IA-5',
        Service = 'ActiveDirectory',
        Permission = 'ActiveDirectory:Ldap:Configuration/*:ReadProperty',
        Lifecycle = 'Preview',
        Author = 'FiraSenax'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $records = @(Get-MtAdPublishedCertificateTemplate)
    $rows = @(foreach ($record in $records) {
        if ($record.Authentication -and $null -eq $record.PrivateKeyFlags) {
            throw "msPKI-Private-Key-Flag is unavailable or malformed for template '$($record.Name)'."
        }
        $compliant = -not ($record.Authentication -and (($record.PrivateKeyFlags -band 0x10) -ne 0))
        $observed = "Authentication=$($record.Authentication); PrivateKeyFlags=$($record.PrivateKeyFlags)"
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "Private-key export disabled for authentication templates"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Published authentication templates disable private-key export.'
}
