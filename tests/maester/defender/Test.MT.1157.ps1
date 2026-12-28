function Test-MtMdeCpuLoadFactor {
    <#
    .SYNOPSIS
        Checks if the average CPU load factor is configured between 20-30%, or the range you set

    .DESCRIPTION
        Tests that the assigned Microsoft Defender Antivirus policies have the
        average CPU load factor configured within the recommended range of 20-30%, or the
        range set by MinimumCpuLoadFactorPercent and MaximumCpuLoadFactorPercent.
        Inappropriate CPU load settings may impact system performance or scan effectiveness.
    .PARAMETER ComplianceLogic
        How the evaluated policies combine into one result. 'EffectivePolicy' (default) passes when at least one policy sets a compliant value and no policy sets a non-compliant value; policies that don't configure the setting are ignored, and it does not check which devices each policy is assigned to. 'AllPolicies' requires every policy to configure the setting compliantly. 'AnyPolicy' requires at least one compliant policy. Unassigned policies included through PolicyFiltering count as if they were assigned.

    .PARAMETER PolicyFiltering
        Determines which Defender Antivirus policies are evaluated. 'OnlyAssigned' (default) checks only assigned policies; 'IncludeUnassigned' includes unassigned policies; 'All' includes every policy.

    .PARAMETER MinimumCpuLoadFactorPercent
        The lowest average CPU load factor, in percent, that passes. 20 by default; 5 to 99.

    .PARAMETER MaximumCpuLoadFactorPercent
        The highest average CPU load factor, in percent, that passes. 30 by default; 5 to 99.
        A value of 0 or 100 is the same as turning CPU throttling off, so neither can be part of the range.

    .EXAMPLE
        Test-MtMdeCpuLoadFactor

        Returns $true if the assigned Defender Antivirus policies together have CPU load factor configured between 20-30%, with no policy setting a non-compliant value.

    .LINK
        https://maester.dev/docs/commands/Test-MtMdeCpuLoadFactor
    #>
    [MaesterTest(
        Id = 'MT.1157',
        Title = 'CPU Load Factor should be within the configured range.',
        Product = 'defender',
        RelatedProduct = 'intune',
        Feature = 'endpoint-antivirus',
        Area = 'devices',
        ResourceType = 'Policy',
        Severity = 'Low',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'None',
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

        # Lowest average CPU load factor, in percent, that passes.
        [ValidateRange(5, 99)]
        [int]$MinimumCpuLoadFactorPercent = 20,

        # Highest average CPU load factor, in percent, that passes.
        [ValidateRange(5, 99)]
        [int]$MaximumCpuLoadFactorPercent = 30
    )

    Write-Verbose "Running Test-MtMdeCpuLoadFactor..."

    if ($MinimumCpuLoadFactorPercent -gt $MaximumCpuLoadFactorPercent) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "MinimumCpuLoadFactorPercent ($MinimumCpuLoadFactorPercent) is greater than MaximumCpuLoadFactorPercent ($MaximumCpuLoadFactorPercent)."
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
        -SettingId "device_vendor_msft_policy_config_defender_avgcpuloadfactor" `
        -ComplianceCheck "Range" `
        -RangeMin $MinimumCpuLoadFactorPercent `
        -RangeMax $MaximumCpuLoadFactorPercent

    $testResult = $compliance.IsCompliant

    $testResultMarkdown = Get-MdeComplianceResultMarkdown -Compliance $compliance -SettingName 'Average CPU load factor' -ExpectedState "correctly configured between $MinimumCpuLoadFactorPercent-$MaximumCpuLoadFactorPercent%"
    Add-MtTestResultDetail -Result $testResultMarkdown

    return $testResult
}
