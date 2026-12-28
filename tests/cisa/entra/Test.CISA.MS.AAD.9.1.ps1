function Test-MtCisaBlockRiskyAgents {
    <#
    .SYNOPSIS
    Checks for an enabled policy that blocks high-risk agent identities across all agent resources.

    .EXAMPLE
    Test-MtCisaBlockRiskyAgents
    #>
    [MaesterTest(
        Id = 'CISA.MS.AAD.9.1',
        Title = 'Risky agent identities SHALL be blocked.',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'ai',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1078.004',
        Control = 'cisa-scuba:MS.AAD.9.1',
        Service = 'Graph',
        Cloud = ('Commercial', 'GCC'),
        License = 'AAD_PREMIUM_P2&AGENT_365',
        Author = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        $candidates = @(Get-MtAgentRiskBlockPolicy -Resource All, AllAgentIdResources -RequireAllClientTypes)
    } catch {
        if ($_.Exception.Response.StatusCode -in 401, 403 -or $_.Exception.StatusCode -in 401, 403) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result 'Microsoft Graph denied access to Conditional Access policies.'
            return $null
        }
        throw
    }

    $passed = $false
    $rows = foreach ($candidate in $candidates) {
        $scope = if ($candidate.Limits.Count) { $candidate.Limits -join ', ' } else { $passed = $true; 'Full scope' }
        "| $(Get-MtSafeMarkdown $candidate.Policy.displayName) | $scope |"
    }
    $message = if ($passed) {
        'Well done. At least one enabled policy blocks high-risk agents across all agent resources.'
    } else {
        'No enabled policy blocks all high-risk agents across all agent resources and client types. Review the policy assignments and remove exclusions or filters.'
    }
    if ($rows) { $message += "`n`n| Policy | Scope |`n| --- | --- |`n" + ($rows -join "`n") }
    Add-MtTestResultDetail -Result $message
    return $passed
}
