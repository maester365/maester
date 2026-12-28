function Test-MtCisaAuditLog {
    <#
    .SYNOPSIS
    Checks state of purview

    .DESCRIPTION
    Microsoft Purview Audit (Standard) logging SHALL be enabled.

    .EXAMPLE
    Test-MtCisaAuditLog

    Returns true if audit log enabled

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaAuditLog
    #>
    [MaesterTest(
        Id = 'CISA.MS.SECURITYSUITE.5.1',
        Title = 'Microsoft Purview Audit (Standard) logging SHALL be enabled.',
        Product = 'exchange',
        RelatedProduct = 'purview',
        Feature = 'audit-logging',
        Area = 'logging-and-detection',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1685.002',
        Control = ('cisa-scuba:MS.SECURITYSUITE.5.1', 'secure-score:mip_search_auditlog'),
        Service = 'ExchangeOnline',
        Author = 'soulemike',
        Contributor = 'JeremyFinney-lgtm'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        $config = Get-MtExo -Request AdminAuditLogConfig
    } catch {
        if ($_.FullyQualifiedErrorId -ne 'MtExoAuditCommandUnavailable') { throw }
        Add-MtTestResultDetail -SkippedBecause NotSupported -Result $_.Exception.Message
        return $null
    }

    $testResult = $config.UnifiedAuditLogIngestionEnabled

    $portalLink = "https://purview.microsoft.com/audit/auditsearch"

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant has [unified audit log enabled]($portalLink)."
    } else {
        $testResultMarkdown = "Your tenant does not have [unified audit log enabled]($portalLink)."
    }

    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
