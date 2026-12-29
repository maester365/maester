function Test-MtAdsecAdcsEsc3 {
    <#
    .SYNOPSIS
    Lists published Certificate Request Agent templates that principals outside Tier 0 can enroll in, when an authentication template accepts agent requests.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5003',
        Title        = 'Ordinary users should not be able to obtain enrollment agent certificates (ESC3)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'High',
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
        return (Complete-AdsecCheck -TestId 'ADSEC.5003' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest, so no certificate template can be used.' -FailSummary 'Not applicable.')
    }
    $unread = 0
    $targets = @($pki.Templates | Where-Object { $_.Published -and $_.Authentication -and $_.AcceptsEnrollmentAgent -and $_.Descriptor -and @(Get-AdsecTemplateEnrollee -Template $_ -Privileged $privileged).Count -gt 0 })
    $agents = 0
    $rows = foreach ($template in $pki.Templates) {
        if (-not ($template.Published -and $template.RequestAgent -and $template.Unguarded)) { continue }
        if ($null -eq $template.Descriptor) { $unread++; continue }
        $enrollees = @(Get-AdsecTemplateEnrollee -Template $template -Privileged $privileged)
        if ($enrollees.Count -eq 0) { continue }
        $agents++
        if ($targets.Count -eq 0) { continue }
        New-AdsecTemplateRow -Template $template -Enrollee $enrollees -Column ([ordered]@{ 'Accepted by' = Format-AdsecList -Value @($targets.DisplayName) -Max 4 })
    }
    $note = @(
        if ($agents -gt 0 -and $targets.Count -eq 0) { "$agents template(s) issue enrollment agent certificates to principals outside Tier 0, but no published authentication template accepts their requests." }
        if ($unread -gt 0) { "The permissions of $unread matching template(s) could not be read." }
    ) -join ' '
    return (Complete-AdsecCheck -TestId 'ADSEC.5003' -Rows $rows -Note $note `
        -PassSummary 'Well done. Principals outside Tier 0 cannot obtain an enrollment agent certificate that an authentication template accepts.' `
        -FailSummary '{0} published template(s) give principals outside Tier 0 enrollment agent certificates, with which they can request sign-in certificates on behalf of other users.')
}
