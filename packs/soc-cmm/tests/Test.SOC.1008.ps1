function Test-MtSocDefenderForCloudPlans {
    <#
    .SYNOPSIS
    Checks that core Microsoft Defender for Cloud plans are enabled on the Azure subscription hosting the SOC workspace.

    .DESCRIPTION
    Queries Microsoft.Security/pricings on the Sentinel subscription and verifies that Defender CSPM (CloudPosture)
    and core workload protection plans (Arm, KeyVaults, StorageAccounts, VirtualMachines) are set to Standard tier.
    #>
    [MaesterTest(
        Id                 = 'SOC.1008',
        Title              = 'Core Microsoft Defender for Cloud workload protection plans are enabled.',
        Product            = 'azure',
        RelatedProduct     = 'defender',
        Feature            = 'subscriptions',
        Area               = 'infrastructure',
        ResourceType       = 'AzureResource',
        Severity           = 'High',
        UserImpact         = 'Low',
        ImplementationCost = 'Medium',
        Mitre              = 'T1190',
        Control            = 'nist-800-53-r5:SI-4',
        Service            = 'Azure',
        Permission         = 'Azure:Role:Security Reader',
        Tag                = ('SOC-CMM', 'SOC-CMM-Services', 'Defender'),
        Author             = 'jusso-dev'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $workspace = Get-MtSocWorkspace
    if (-not $workspace) {
        Add-MtTestResultDetail -SkippedBecause NotApplicable
        return $null
    }

    $uri = "subscriptions/$($workspace.SubscriptionId)/providers/Microsoft.Security/pricings"
    $response = Invoke-MtAzureRequest -RelativeUri $uri -ApiVersion '2024-01-01'
    if ($null -eq $response) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $pricings = @($(if ($response.PSObject.Properties['value']) { $response.value } else { $response }))
    $corePlans = @('CloudPosture', 'Arm', 'KeyVaults', 'StorageAccounts', 'VirtualMachines')

    $planMap = @{}
    foreach ($p in $pricings) {
        if ($p.name) {
            $planMap[[string]$p.name] = [string]$p.properties.pricingTier
        }
    }

    $disabledPlans = [System.Collections.Generic.List[string]]::new()
    $md = [System.Collections.Generic.List[string]]::new()
    $md.Add('| Defender for Cloud Plan | Tier | Status |')
    $md.Add('| --- | --- | --- |')

    foreach ($plan in $corePlans) {
        $tier = if ($planMap.ContainsKey($plan)) { $planMap[$plan] } else { 'Free' }
        if ($tier -eq 'Standard') {
            $md.Add("| $plan | $tier | ✅ Enabled |")
        } else {
            $disabledPlans.Add($plan)
            $md.Add("| $plan | $tier | ❌ Disabled |")
        }
    }

    if ($disabledPlans.Count -eq 0) {
        Add-MtTestResultDetail -Result ("Well done. All $($corePlans.Count) core Microsoft Defender for Cloud plans are enabled on subscription ``$($workspace.SubscriptionId)``.`n`n" + ($md -join "`n"))
        return $true
    }

    Add-MtTestResultDetail -Result ("$($disabledPlans.Count) core Microsoft Defender for Cloud plan(s) are not set to Standard tier: $($disabledPlans -join ', ').`n`n" + ($md -join "`n"))
    return $false
}
