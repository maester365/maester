function Test-MtCisaManagedDevice {
    <#
    .SYNOPSIS
    Checks if a Conditional Access policy requiring managed device is enabled

    .DESCRIPTION
    Managed devices SHOULD be required for authentication.

    .EXAMPLE
    Test-MtCisaManagedDevice

    Returns true if at least one policy requires managed devices

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaManagedDevice
    #>
    [MaesterTest(
        Id = 'CISA.MS.AAD.3.7',
        Title = 'Managed devices SHOULD be required for authentication.',
        Product = 'entra',
        Feature = 'conditional-access',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'High',
        ImplementationCost = 'High',
        Mitre = 'T1078.004',
        Control = 'cisa-scuba:MS.AAD.3.7',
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
            $_.conditions.applications.includeApplications -contains 'All' -and
            $_.conditions.users.includeUsers -contains 'All' -and
            (
                $_.grantControls.builtInControls -contains 'compliantDevice' -or
                $_.grantControls.builtInControls -contains 'domainJoinedDevice'
            )
        })

    $testResult = $policies.Count -ge 1

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant has one or more policies with a compliant-device or Microsoft Entra hybrid-joined-device grant control:`n`n%TestResult%"
    } else {
        $testResultMarkdown = 'No enabled Conditional Access policy targeting all users and all resources includes a compliant-device or Microsoft Entra hybrid-joined-device grant control.'
    }
    Add-MtTestResultDetail -Result $testResultMarkdown -GraphObjectType ConditionalAccess -GraphObjects $policies

    return $testResult
}
