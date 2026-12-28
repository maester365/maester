function Test-MtAdsecAdcsEsc1 {
    <#
    .SYNOPSIS
    Lists published templates where principals outside Tier 0 can supply the subject of an authentication certificate without approval.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5001',
        Title        = 'Certificate templates should not let ordinary users request authentication certificates for anyone (ESC1)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'Critical',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1649'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:nTSecurityDescriptor:ReadControl'),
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
        return (Complete-AdsecCheck -TestId 'ADSEC.5001' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest, so no certificate template can be used.' -FailSummary 'Not applicable.')
    }
    $unread = 0
    $rows = foreach ($template in $pki.Templates) {
        if (-not ($template.Published -and $template.SuppliesSubject -and $template.Authentication -and $template.Unguarded)) { continue }
        if ($null -eq $template.Descriptor) { $unread++; continue }
        $enrollees = @(Get-AdsecTemplateEnrollee -Template $template -Privileged $privileged)
        if ($enrollees.Count -eq 0) { continue }
        New-AdsecTemplateRow -Template $template -Enrollee $enrollees -Column ([ordered]@{ EKUs = Format-AdsecEku -Template $template })
    }
    $note = if ($unread -gt 0) { "The permissions of $unread matching template(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.5001' -Rows $rows -Note $note `
        -PassSummary 'Well done. No published template lets a principal outside Tier 0 request an authentication certificate in another name.' `
        -FailSummary '{0} published template(s) let principals outside Tier 0 request a sign-in certificate for any account, including Domain Admins.')
}
