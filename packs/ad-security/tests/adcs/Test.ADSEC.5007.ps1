function Test-MtAdsecAdcsEsc13 {
    <#
    .SYNOPSIS
    Lists published templates whose issuance policy is linked to a group and that principals outside Tier 0 can enroll in.
    #>
    [MaesterTest(
        Id           = 'ADSEC.5007',
        Title        = 'Certificate templates should not grant group membership to ordinary enrollees (ESC13)',
        Product      = 'ad',
        Feature      = 'certificate-services',
        Area         = 'privileged-access',
        ResourceType = 'CertificateAuthority',
        Severity     = 'High',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1649', 'T1078.002'),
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
        return (Complete-AdsecCheck -TestId 'ADSEC.5007' -Rows @() -PassSummary 'No enterprise certification authority is registered in the forest, so no certificate template can be used.' -FailSummary 'Not applicable.')
    }
    $unread = 0
    if ($pki.GroupLinkedPolicies.Count -eq 0) {
        return (Complete-AdsecCheck -TestId 'ADSEC.5007' -Rows @() -PassSummary 'No issuance policy is linked to a group.' -FailSummary 'Not applicable.')
    }
    $links = @{}
    foreach ($policy in $pki.GroupLinkedPolicies) { $links[$policy.Oid] = $policy }
    $rows = foreach ($template in $pki.Templates) {
        $linked = @($template.Policies | Where-Object { $links.ContainsKey($_) } | ForEach-Object { $links[$_] })
        if (-not ($template.Published -and $template.Authentication -and $template.Unguarded -and $linked.Count -gt 0)) { continue }
        if ($null -eq $template.Descriptor) { $unread++; continue }
        $enrollees = @(Get-AdsecTemplateEnrollee -Template $template -Privileged $privileged)
        if ($enrollees.Count -eq 0) { continue }
        New-AdsecTemplateRow -Template $template -Enrollee $enrollees -Column ([ordered]@{
                'Issuance policy' = Format-AdsecList -Value @($linked | ForEach-Object { if ($_.Name) { $_.Name } else { $_.Oid } })
                'Linked group'    = Format-AdsecList -Value @($linked | ForEach-Object { Get-AdsecDnLabel -DistinguishedName $_.Group })
            })
    }
    $note = if ($unread -gt 0) { "The permissions of $unread matching template(s) could not be read." }
    return (Complete-AdsecCheck -TestId 'ADSEC.5007' -Rows $rows -Note $note `
        -PassSummary "Well done. No published template open to principals outside Tier 0 carries an issuance policy linked to a group ($($pki.GroupLinkedPolicies.Count) linked policy(ies) found)." `
        -FailSummary '{0} published template(s) give principals outside Tier 0 the membership of a linked group when they sign in with the certificate.')
}
