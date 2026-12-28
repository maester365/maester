function Test-MtCaAgentRiskBlockPolicy {
    <#
    .Synopsis
    Checks if the tenant has at least one Conditional Access policy that blocks agent identities based on their risk level.

    .Description
    Organizations should block agent identities that are detected as high risk by Microsoft Entra ID Protection to helping prevent potentially compromised AI agents from accessing your organization's resources.

    Learn more:
    https://learn.microsoft.com/entra/identity/conditional-access/policy-agent-block-high-risk

    .Example
    Test-MtCaAgentRiskBlockPolicy

    .LINK
    https://maester.dev/docs/commands/Test-MtCaAgentRiskBlockPolicy
    #>
    [MaesterTest(
        Id = 'MT.1181',
        Title = 'Conditional Access policy is present that blocks high agent risk sign-ins.',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'ai',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1078.004',
        Control = ('nist-800-53-r5:AC-2(12)', 'nist-800-53-r5:AC-2(13)'),
        Service = 'Graph',
        License = 'AAD_PREMIUM_P2&AGENT_365',
        Author = 'ExeqZ'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    $policiesResult = @(Get-MtAgentRiskBlockPolicy | Where-Object { -not $_.Limits.Count } | ForEach-Object { $_.Policy })
    $result = $policiesResult.Count -gt 0

    if ( $result ) {
        $testResult = "Well done! The following Conditional Access policies sufficiently block high-risk agent identities:`n`n%TestResult%"
    } else {
        $testResult = 'No enabled Conditional Access policy found that blocks high risk for all agent identities and all resources.'
    }

    Add-MtTestResultDetail -Result $testResult -GraphObjects $policiesResult -GraphObjectType ConditionalAccess
    return $result
}
