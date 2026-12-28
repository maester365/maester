function Test-MtMdeCloudExtendedTimeout {
    <#
    .SYNOPSIS
        Checks if cloud extended timeout is configured between 30-50 seconds, or the range you set

    .DESCRIPTION
        Tests that the assigned Microsoft Defender Antivirus policies have the
        cloud extended timeout configured within the recommended range of 30-50 seconds, or the
        range set by MinimumCloudExtendedTimeoutSeconds and MaximumCloudExtendedTimeoutSeconds.
        Insufficient cloud timeout may prevent thorough analysis of suspicious files.
    .PARAMETER ComplianceLogic
        How the evaluated policies combine into one result. 'EffectivePolicy' (default) passes when at least one policy sets a compliant value and no policy sets a non-compliant value; policies that don't configure the setting are ignored, and it does not check which devices each policy is assigned to. 'AllPolicies' requires every policy to configure the setting compliantly. 'AnyPolicy' requires at least one compliant policy. Unassigned policies included through PolicyFiltering count as if they were assigned.

    .PARAMETER PolicyFiltering
        Determines which Defender Antivirus policies are evaluated. 'OnlyAssigned' (default) checks only assigned policies; 'IncludeUnassigned' includes unassigned policies; 'All' includes every policy.

    .PARAMETER MinimumCloudExtendedTimeoutSeconds
        The shortest cloud extended timeout, in seconds, that passes. 30 by default; 1 to 50.

    .PARAMETER MaximumCloudExtendedTimeoutSeconds
        The longest cloud extended timeout, in seconds, that passes. 50 by default; 1 to 50.

    .EXAMPLE
        Test-MtMdeCloudExtendedTimeout

        Returns $true if the assigned Defender Antivirus policies together have cloud extended timeout configured between 30-50 seconds, with no policy setting a non-compliant value.

    .LINK
        https://maester.dev/docs/commands/Test-MtMdeCloudExtendedTimeout
    #>
    [MaesterTest(
        Id = 'MT.1162',
        Title = 'Cloud Extended Timeout should be within the configured range.',
        Product = 'defender',
        RelatedProduct = 'intune',
        Feature = 'endpoint-antivirus',
        Area = 'devices',
        ResourceType = 'Policy',
        Severity = 'Low',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1204.002',
        Service = 'Graph',
        Author = 'bdrogja',
        Contributor = ('Gbenrotto', 'julien-ly')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'DefenderEndpointComplianceLogic')]
        [ValidateSet('EffectivePolicy', 'AllPolicies', 'AnyPolicy')]
        [string]$ComplianceLogic = 'EffectivePolicy',

        [MaesterParameter(Setting = 'DefenderEndpointPolicyFiltering')]
        [ValidateSet('All', 'IncludeUnassigned', 'OnlyAssigned')]
        [string]$PolicyFiltering = 'OnlyAssigned',

        # Shortest cloud extended timeout, in seconds, that passes.
        [ValidateRange(1, 50)]
        [int]$MinimumCloudExtendedTimeoutSeconds = 30,

        # Longest cloud extended timeout, in seconds, that passes.
        [ValidateRange(1, 50)]
        [int]$MaximumCloudExtendedTimeoutSeconds = 50
    )

    Write-Verbose "Running Test-MtMdeCloudExtendedTimeout..."

    if ($MinimumCloudExtendedTimeoutSeconds -gt $MaximumCloudExtendedTimeoutSeconds) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "MinimumCloudExtendedTimeoutSeconds ($MinimumCloudExtendedTimeoutSeconds) is greater than MaximumCloudExtendedTimeoutSeconds ($MaximumCloudExtendedTimeoutSeconds)."
        return $null
    }

    $deviceCount = 0
    $policyConfig = $null
    $deviceCount = Get-MdeDeviceCount
    $policyConfig = Get-MdePolicyConfiguration -PolicyFiltering $PolicyFiltering

if ($deviceCount -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "No MDE-managed Windows devices found"
        return $null
    }

    if ($policyConfig.TotalCount -eq 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "No assigned policy configures Microsoft Defender Antivirus"
        return $null
    }

    $compliance = Test-MdePolicyCompliance -PolicyConfiguration $policyConfig `
        -ComplianceLogic $ComplianceLogic `
        -SettingId "device_vendor_msft_policy_config_defender_cloudextendedtimeout" `
        -ComplianceCheck "Range" `
        -RangeMin $MinimumCloudExtendedTimeoutSeconds `
        -RangeMax $MaximumCloudExtendedTimeoutSeconds

    $testResult = $compliance.IsCompliant

    $testResultMarkdown = Get-MdeComplianceResultMarkdown -Compliance $compliance -SettingName 'Cloud extended timeout' -ExpectedState "correctly configured between $MinimumCloudExtendedTimeoutSeconds-$MaximumCloudExtendedTimeoutSeconds seconds"
    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
