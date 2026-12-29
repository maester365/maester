function Test-MtAdsecAdcsTemplateKeySize {
    <#
    .SYNOPSIS
    Lists published RSA templates whose minimum key size is below 2048 bits.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5010',
        Title        = 'Published certificate templates should require RSA keys of at least 2048 bits',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'Medium',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1649'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:configuration:ReadProperty'),
        Tag          = ('ADSEC', 'ADCS')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    $privileged = Get-AdsecPrivilegedPrincipal
    if ($null -eq $privileged) { return (Complete-AdsecInvestigate -Reason 'The privileged groups could not be read, so Tier 0 principals cannot be told apart from others.') }
    $pki = Get-AdsecPkiState
    if ($null -eq $pki -or -not $pki.Readable) { return (Complete-AdsecInvestigate -Reason 'The AD CS objects in the configuration partition could not be read.') }
    if ($pki.Cas.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.5010' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest, so no certificate template can be used.' -FailSummary 'Not applicable.')
    }
    $rows = foreach ($template in $pki.Templates) {
        if (-not $template.Published -or $template.IsEcc -or $template.MinimalKeySize -ge 2048) { continue }
        New-AdsecTemplateRow -Template $template -NoEnrollee -Column ([ordered]@{ 'Minimum key size' = if ($template.MinimalKeySize -gt 0) { "$($template.MinimalKeySize) bits" } else { 'Not set' }; 'Schema version' = $template.SchemaVersion })
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.5010' -Rows $rows `
        -PassSummary 'Well done. Every published RSA template requires keys of at least 2048 bits.' `
        -FailSummary '{0} published template(s) allow RSA keys shorter than 2048 bits.')
}
