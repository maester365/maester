function Test-MtMdeSignatureUpdateInterval {
    <#
    .SYNOPSIS
        Checks if signature update interval is configured between 1-4 hours, or the range you set

    .DESCRIPTION
        Tests that the assigned Microsoft Defender Antivirus policies have the
        signature update interval configured within the recommended range of 1-4 hours, or the
        range set by MinimumSignatureUpdateIntervalHours and MaximumSignatureUpdateIntervalHours.
        Infrequent signature updates reduce detection of the latest threats.
    .PARAMETER ComplianceLogic
        How the evaluated policies combine into one result. 'EffectivePolicy' (default) passes when at least one policy sets a compliant value and no policy sets a non-compliant value; policies that don't configure the setting are ignored, and it does not check which devices each policy is assigned to. 'AllPolicies' requires every policy to configure the setting compliantly. 'AnyPolicy' requires at least one compliant policy. Unassigned policies included through PolicyFiltering count as if they were assigned.

    .PARAMETER PolicyFiltering
        Determines which Defender Antivirus policies are evaluated. 'OnlyAssigned' (default) checks only assigned policies; 'IncludeUnassigned' includes unassigned policies; 'All' includes every policy.

    .PARAMETER MinimumSignatureUpdateIntervalHours
        The shortest signature update interval, in hours, that passes. 1 by default; 1 to 24.

    .PARAMETER MaximumSignatureUpdateIntervalHours
        The longest signature update interval, in hours, that passes. 4 by default; 1 to 24.

    .EXAMPLE
        Test-MtMdeSignatureUpdateInterval

        Returns $true if the assigned Defender Antivirus policies together have signature update interval configured between 1-4 hours, with no policy setting a non-compliant value.

    .LINK
        https://maester.dev/docs/commands/Test-MtMdeSignatureUpdateInterval
    #>
    [MaesterTest(
        Id = 'MT.1163',
        Title = 'Signature Update Interval should be within the configured range.',
        Product = 'defender',
        RelatedProduct = 'intune',
        Feature = 'endpoint-antivirus',
        Area = 'devices',
        ResourceType = 'Policy',
        Severity = 'Low',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1204.002',
        Control = 'nist-800-53-r5:SI-3',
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

        # Shortest signature update interval, in hours, that passes.
        [ValidateRange(1, 24)]
        [int]$MinimumSignatureUpdateIntervalHours = 1,

        # Longest signature update interval, in hours, that passes.
        [ValidateRange(1, 24)]
        [int]$MaximumSignatureUpdateIntervalHours = 4
    )

    Write-Verbose "Running Test-MtMdeSignatureUpdateInterval..."

    if ($MinimumSignatureUpdateIntervalHours -gt $MaximumSignatureUpdateIntervalHours) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "MinimumSignatureUpdateIntervalHours ($MinimumSignatureUpdateIntervalHours) is greater than MaximumSignatureUpdateIntervalHours ($MaximumSignatureUpdateIntervalHours)."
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
        -SettingId "device_vendor_msft_policy_config_defender_signatureupdateinterval" `
        -ComplianceCheck "Range" `
        -RangeMin $MinimumSignatureUpdateIntervalHours `
        -RangeMax $MaximumSignatureUpdateIntervalHours

    $testResult = $compliance.IsCompliant

    $testResultMarkdown = Get-MdeComplianceResultMarkdown -Compliance $compliance -SettingName 'Signature update interval' -ExpectedState "correctly configured between $MinimumSignatureUpdateIntervalHours-$MaximumSignatureUpdateIntervalHours hours"
    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
