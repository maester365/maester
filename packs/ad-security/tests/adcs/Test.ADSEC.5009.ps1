function Test-MtAdsecAdcsSuppliedSubject {
    <#
    .SYNOPSIS
    Lists published templates, other than those reported for ESC1, that let principals outside Tier 0 supply the subject.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5009',
        Title        = 'Templates that let the requester supply the subject should be limited to those who need them',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'Low',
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
        return (Complete-AdsecCheck -TestId 'ADSEC.5009' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest, so no certificate template can be used.' -FailSummary 'Not applicable.')
    }
    $unread = 0
    $rows = foreach ($template in $pki.Templates) {
        if (-not ($template.Published -and $template.SuppliesSubject -and -not ($template.Authentication -and $template.Unguarded))) { continue }
        if ($null -eq $template.Descriptor) { $unread++; continue }
        $enrollees = @(Get-AdsecTemplateEnrollee -Template $template -Privileged $privileged)
        if ($enrollees.Count -eq 0) { continue }
        New-AdsecTemplateRow -Template $template -Enrollee $enrollees -Column ([ordered]@{ EKUs = Format-AdsecEku -Template $template; 'Manager approval' = if ($template.ManagerApproval) { 'Yes' } else { 'No' }; 'Signatures required' = $template.RaSignature })
    }
    $note = if ($unread -gt 0) { "The permissions of $unread matching template(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.5009' -Rows $rows -Note $note `
        -PassSummary 'Well done. No other published template lets principals outside Tier 0 supply the subject of a certificate.' `
        -FailSummary '{0} published template(s) let principals outside Tier 0 supply the subject of a certificate. Confirm each is needed.')
}
