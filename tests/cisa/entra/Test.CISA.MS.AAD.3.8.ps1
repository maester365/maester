function Test-MtCisaManagedDeviceRegistration {
    <#
    .SYNOPSIS
    Checks if a policy is enabled requiring a managed device for registration

    .DESCRIPTION
    Managed Devices SHOULD be required to register MFA.

    .EXAMPLE
    Test-MtCisaManagedDeviceRegistration

    Returns true if at least one policy requires MFA for registration

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaManagedDeviceRegistration
    #>
    [MaesterTest(
        Id = 'CISA.MS.AAD.3.8',
        Title = 'Managed Devices SHOULD be required to register MFA.',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'authentication',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Medium',
        ImplementationCost = 'Medium',
        Mitre = ('T1078.004', 'T1098.005'),
        Control = 'cisa-scuba:MS.AAD.3.8',
        Service = 'Graph',
        License = 'AAD_PREMIUM',
        Author = 'soulemike',
        Contributor = ('michaelmsonne', 'kij')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Retained for compatibility; either managed-device control is accepted regardless of this switch.
        [switch] $SkipHybridJoinCheck
    )

    # Preserve support for existing Maester 2.x configurations without changing the evaluated condition.
    $null = $SkipHybridJoinCheck

    $policies = @(Get-MtConditionalAccessPolicy | Where-Object {
            $_.state -eq 'enabled' -and
            $_.conditions.applications.includeUserActions -contains 'urn:user:registersecurityinfo' -and
            $_.conditions.users.includeUsers -contains 'All' -and
            (
                $_.grantControls.builtInControls -contains 'compliantDevice' -or
                $_.grantControls.builtInControls -contains 'domainJoinedDevice'
            )
        })

    $testResult = $policies.Count -ge 1

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant has one or more policies with a managed-device grant control for security information registration:`n`n%TestResult%"
    } else {
        $testResultMarkdown = 'No enabled Conditional Access policy targeting all users for security information registration includes a compliant-device or Microsoft Entra hybrid-joined-device grant control.'
    }
    Add-MtTestResultDetail -Result $testResultMarkdown -GraphObjectType ConditionalAccess -GraphObjects $policies

    return $testResult
}
