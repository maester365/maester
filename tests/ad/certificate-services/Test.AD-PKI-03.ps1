function Test-MtAdCertificateTemplateEnrollmentAgent {
    <#
    .SYNOPSIS
    Published enrollment-agent templates should gate issuance.
    .DESCRIPTION
    Published enrollment-agent templates gate issuance.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'AD-PKI-03',
        Title = 'Published enrollment-agent templates should gate issuance.',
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
        $agent = $record.Eku -contains '1.3.6.1.4.1.311.20.2.1'
        if ($agent -and $null -eq $record.IssuanceGated) {
            throw "Issuance gate evidence is unavailable or malformed for template '$($record.Name)'."
        }
        $compliant = -not $agent -or $record.IssuanceGated
        $observed = "EnrollmentAgent=$agent; EnrollmentFlags=$($record.EnrollmentFlags); Signatures=$($record.AuthorizedSignatures)"
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "Manager approval or authorized signatures for enrollment-agent issuance"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Published enrollment-agent templates gate issuance.'
}
