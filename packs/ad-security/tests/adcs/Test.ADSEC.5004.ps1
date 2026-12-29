function Test-MtAdsecAdcsEsc4 {
    <#
    .SYNOPSIS
    Lists principals outside Tier 0 that can change or take control of published certificate templates.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5004',
        Title        = 'Only Tier 0 principals should be able to change published certificate templates (ESC4)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1649', 'T1222.001'),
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
        return (Complete-AdsecCheck -TestId 'ADSEC.5004' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest, so no certificate template can be used.' -FailSummary 'Not applicable.')
    }
    $unread = 0
    $expected = Get-AdsecPkiExpectedSid -State $pki
    $rights = @{ Property = @('msPKI-Certificate-Name-Flag', 'msPKI-Enrollment-Flag', 'msPKI-RA-Signature', 'pKIExtendedKeyUsage', 'msPKI-Certificate-Application-Policy', 'msPKI-Certificate-Policy', 'msPKI-RA-Application-Policies'); ExtendedRight = @() }
    $unpublished = 0
    $rows = foreach ($template in $pki.Templates) {
        if ($null -eq $template.Descriptor) { if ($template.Published) { $unread++ }; continue }
        foreach ($grant in Get-AdsecControlPrincipal -Descriptor $template.Descriptor -Privileged $privileged -ExpectedSid $expected -IncludeOwner -RightParameters $rights) {
            $grant.Rights = @($grant.Rights | Where-Object { $_ -notlike 'ControlAccess*' -and $_ -notlike 'Self*' })
            if ($grant.Rights.Count -eq 0) { continue }
            if (-not $template.Published) { $unpublished++; continue }
            New-AdsecPrincipalRow -Grant $grant -Id $template.Name, $template.DisplayName, $template.DistinguishedName -Before ([ordered]@{ Template = $template.DisplayName })
        }
    }
    $note = @(
        if ($unpublished -gt 0) { "$unpublished permission(s) of the same kind are on unpublished templates; they become exploitable if a CA publishes those templates." }
        if ($unread -gt 0) { "The permissions of $unread published template(s) could not be read." }
    ) -join ' '
    return (Complete-AdsecCheck -TestId 'ADSEC.5004' -Rows $rows -Note $note `
        -PassSummary 'Well done. Only Tier 0 principals can change the published certificate templates.' `
        -FailSummary '{0} permission(s) let principals outside Tier 0 change published certificate templates, and so make them issue sign-in certificates for any account.')
}
