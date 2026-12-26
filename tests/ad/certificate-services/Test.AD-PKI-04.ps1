function Test-MtAdCertificateTemplateSecurityExtension {
    <#
    .SYNOPSIS
    Published authentication templates should include the AD security extension.
    .DESCRIPTION
    Published authentication templates include the AD SID security extension.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'AD-PKI-04',
        Title = 'Published authentication templates should include the AD security extension.',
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
        if ($record.Authentication -and $null -eq $record.EnrollmentFlags) {
            throw "msPKI-Enrollment-Flag is unavailable or malformed for template '$($record.Name)'."
        }
        $compliant = -not ($record.Authentication -and (($record.EnrollmentFlags -band 0x80000) -ne 0))
        $observed = "Authentication=$($record.Authentication); EnrollmentFlags=$($record.EnrollmentFlags)"
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "CT_FLAG_NO_SECURITY_EXTENSION absent on authentication templates"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Published authentication templates include the AD SID security extension.'
}
