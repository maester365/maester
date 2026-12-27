function Test-MtAdCertificateTemplateValidity {
    <#
    .SYNOPSIS
    Published authentication certificate validity should be bounded.
    .DESCRIPTION
    Published authentication template validity is bounded.
    Reads the configured inventory and returns a single Boolean; missing or malformed evidence is an error.
    #>
    [MaesterTest(
        Id = 'AD-PKI-06',
        Title = 'Published authentication certificate validity should be bounded.',
        Product = 'ad',
        Feature = 'certificate-services',
        Area = 'authentication',
        ResourceType = 'CertificateAuthority',
        Severity = 'Low',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = 'None',
        Control = 'nist-800-53-r5:SC-17',
        Service = 'ActiveDirectory',
        Permission = 'ActiveDirectory:Ldap:Configuration/*:ReadProperty',
        Lifecycle = 'Preview',
        Author = 'FiraSenax'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Longest validity period, in days, for a published authentication certificate template.
        [ValidateRange(1, 36500)]
        [int] $MaximumValidityDays = 365
    )

    $records = @(Get-MtAdPublishedCertificateTemplate)
    $rows = @(foreach ($record in $records) {
        if (-not $record.Authentication) { continue }
        $days = ConvertFrom-MtAdCertificatePeriod (Get-MtPkiProperty $record.Raw 'pKIExpirationPeriod')
        $observed = "$days days"
        $compliant = $days -le $MaximumValidityDays
        [pscustomobject]@{
            Name = $record.Name; Id = $record.Id; Observed = $observed
            Expected = "At most $MaximumValidityDays days"; Compliant = $compliant
        }
    })
    return Add-MtPkiResultDetail -Rows $rows -Summary 'Published authentication template validity is bounded.'
}
