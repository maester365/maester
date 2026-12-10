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

    $policies =  Get-MtConditionalAccessPolicy | Where-Object { $_.state -eq 'enabled'}

    $policiesResult = New-Object System.Collections.ArrayList
    $result = $false

    foreach ($policy in $policies) {
        # Count a policy only when it covers all agent identities and all resources, as the remediation asks:
        # an exclusion or a filter leaves some agents or resources unprotected.
        $agents = $policy.conditions.clientApplications
        $resources = $policy.conditions.applications
        if (
            $policy.conditions.agentIdRiskLevels -match 'high' -and
            $policy.grantControls.builtInControls -match 'block' -and
            'All' -in @($agents.includeAgentIdServicePrincipals) -and
            @($agents.excludeAgentIdServicePrincipals | Where-Object { $_ }).Count -eq 0 -and
            -not $agents.agentIdServicePrincipalFilter -and
            'All' -in @($resources.includeApplications) -and
            @($resources.excludeApplications | Where-Object { $_ }).Count -eq 0 -and
            -not $resources.applicationFilter
        ) {
            $result = $true
            $policiesResult.Add($policy) | Out-Null
        } else {
            $CurrentResult = $false
        }
        Write-Verbose "$($policy.displayName) - $CurrentResult"
    }

    if ( $result ) {
        $testResult = "Well done! The following Conditional Access policies sufficiently block high-risk agent identities:`n`n%TestResult%"
    } else {
        $testResult = 'No enabled Conditional Access policy found that blocks high risk for all agent identities and all resources.'
    }

    Add-MtTestResultDetail -Result $testResult -GraphObjects $policiesResult -GraphObjectType ConditionalAccess
    return $result
}
