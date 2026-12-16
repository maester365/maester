function Test-MtCisaRequireActivationApproval {
    <#
    .SYNOPSIS
    Checks for approval requirement on activation of Global Admin role

    .DESCRIPTION
    Activation of the Global Administrator role SHALL require approval.

    .EXAMPLE
    Test-MtCisaRequireActivationApproval

    Returns true if the Global Administrator role requires approval on activation

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaRequireActivationApproval
    #>
    [MaesterTest(
        Id = 'CISA.MS.AAD.7.6',
        Title = 'Activation of the Global Administrator role SHALL require approval.',
        Product = 'entra',
        Feature = 'privileged-identity-management',
        Area = 'privileged-access',
        ResourceType = 'DirectoryRole',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1098.003', 'T1548.005'),
        Control = 'cisa-scuba:MS.AAD.7.6',
        Service = 'Graph',
        License = ('AAD_PREMIUM_P2', 'Entra_Identity_Governance'),
        Author = 'soulemike',
        Contributor = ('ThorNicolai', 'JeanPhilippeGeorge', 'JeremyFinney-lgtm')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $globalAdministratorsRole = Get-MtRole | Where-Object {`
            $_.id -eq "62e90394-69f5-4237-9190-012177145e10" }

    $policySplat = @{
        ApiVersion      = "v1.0"
        RelativeUri     = "policies/roleManagementPolicyAssignments"
        Filter          = "scopeId eq '/' and scopeType eq 'DirectoryRole' and roleDefinitionId eq '$($globalAdministratorsRole.id)'"
        QueryParameters = @{
            expand = "policy(expand=rules)"
        }
    }
    try {
        $policy = Invoke-MtGraphRequest @policySplat -ErrorAction Stop
    } catch {
        if ($_.ErrorDetails.Message -match '"code"\s*:\s*"AadPremiumLicenseRequired"') {
            Add-MtTestResultDetail -SkippedBecause NotLicensedEntraIDP2OrGovernance
            return $null
        }
        throw
    }

    $testResult = ($policy.policy.rules | Where-Object {`
                $_.'@odata.type' -eq "#microsoft.graph.unifiedRoleManagementPolicyApprovalRule"
        }).setting.isApprovalRequired -eq $true

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant requires approval for the activation of the Global Administrator role.`n`n**Data source:** Microsoft Graph PIM role-management policy data."
    } else {
        $testResultMarkdown = "Your tenant does not require approval for the activation of the Global Administrator role.`n`n**Data source:** Microsoft Graph PIM role-management policy data."
    }
    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
