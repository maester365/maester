function Test-MtAdCertificateTemplateAnyPurpose {
    <#
    .SYNOPSIS
    Published templates should gate certificates with unrestricted purposes.
    .DESCRIPTION
    Published unrestricted-purpose templates gate issuance.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'AD-PKI-02',
        Title = 'Published templates should gate certificates with unrestricted purposes.',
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
        $unrestricted = $record.Eku.Count -eq 0 -or $record.Eku -contains '2.5.29.37.0'
        if ($unrestricted -and $null -eq $record.IssuanceGated) {
            throw "Issuance gate evidence is unavailable or malformed for template '$($record.Name)'."
        }
        $compliant = -not $unrestricted -or $record.IssuanceGated
        $observed = "EKU=$($record.Eku -join ','); EnrollmentFlags=$($record.EnrollmentFlags); Signatures=$($record.AuthorizedSignatures)"
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "Explicit certificate purposes or gated issuance"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Published unrestricted-purpose templates gate issuance.'
}
