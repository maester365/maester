function Get-MdePolicyConfiguration {
    <#
    .SYNOPSIS
        Gets Microsoft Defender Antivirus policies that are assigned to devices

    .DESCRIPTION
        Retrieves configuration policies from Microsoft Graph, filters for
        Defender Antivirus policies on Windows, and optionally checks which
        ones are actually assigned based on the MDE configuration.

        Defender settings can also be set outside an Antivirus policy, in Windows security baselines and
        settings catalog policies. These Windows policies are
        returned as SupplementalPolicies when they set at least one Defender setting
        (device_vendor_msft_policy_config_defender_* or device_vendor_msft_defender_configuration_*) other than attack
        surface reduction rules and controlled folder access, which are not Antivirus settings. Test-MdePolicyCompliance
        counts a supplemental policy only when it sets the setting being checked, so a baseline that leaves a
        setting alone changes nothing.
        Older template-based security baselines (deviceManagement/intents) are not read.

    .EXAMPLE
        Get-MdePolicyConfiguration

        Returns a hashtable with the ConfigurationPolicies (Defender Antivirus) and SupplementalPolicies
        (security baselines and settings catalog policies with Defender settings) arrays, and TotalCount, the number
        of both, which the checks use to skip a tenant where no policy configures Defender Antivirus.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [ValidateSet('All', 'IncludeUnassigned', 'OnlyAssigned')]
        [string]$PolicyFiltering = 'OnlyAssigned'
    )

    # Errors are not caught: turning a failed read into zero policies would skip the checks with a misleading
    # "no assigned policies" reason. The error reaches the engine, which reports the check as Error.
    $mdeConfig = Get-MdeConfiguration

    if (-not $mdeConfig) {
        Write-Verbose "Unable to retrieve MDE configuration"
        return @{
            ConfigurationPolicies = @()
            TotalCount = 0
            Error = "Failed to retrieve MDE configuration"
        }
    }

    # Find Microsoft Defender Antivirus policies for Windows, and the other Windows policies that can set the same
    # Defender settings: security baselines (templateFamily 'baseline') and settings catalog policies ('none').
    $configPolicies = @()
    $supplementalPolicies = @()
    if ($mdeConfig.ConfigurationPolicies) {
        $windowsPolicies = @($mdeConfig.ConfigurationPolicies | Where-Object { $_.platforms -eq "windows10" })
        $configPolicies = @($windowsPolicies | Where-Object {
            $_.templateReference.templateDisplayName -eq "Microsoft Defender Antivirus"
        })
        $supplementalPolicies = @($windowsPolicies | Where-Object {
            $_.templateReference.templateDisplayName -ne "Microsoft Defender Antivirus" -and
            $_.templateReference.templateFamily -in 'baseline', 'none'
        })
    }

    # Apply policy filtering based on the cmdlet parameter.
    if ($PolicyFiltering -in "All", "IncludeUnassigned") {
        # Include all matching policies regardless of assignment status
        Write-Verbose "Policy filtering: $PolicyFiltering - Including all $($configPolicies.Count) Antivirus and $($supplementalPolicies.Count) supplemental policies"
    } else {
        # "OnlyAssigned" (default): only include policies with active assignments
        $configPolicies = @($configPolicies | Where-Object { Test-MdePolicyHasAssignment -PolicyId $_.id })
        $supplementalPolicies = @($supplementalPolicies | Where-Object { Test-MdePolicyHasAssignment -PolicyId $_.id })
        Write-Verbose "Found $($configPolicies.Count) assigned Antivirus and $($supplementalPolicies.Count) assigned supplemental policies"
    }

    # Keep only the supplemental policies that set at least one Defender Antivirus setting: a tenant can manage
    # Defender through a security baseline alone, and the checks should evaluate it rather than skip. The settings
    # are read through the session cache, so Test-MdePolicyCompliance reads them again at no cost. Errors are not
    # caught, for the same reason as above.
    # Attack surface reduction (ASR) rules and controlled folder access share the Defender prefix, but no check
    # reads them: a policy that sets nothing else must not turn a skipped tenant into a failed one.
    $supplementalPolicies = @($supplementalPolicies | Where-Object {
            $settingsParams = @{
                RelativeUri = "deviceManagement/configurationPolicies/$($_.id)/settings"
                ApiVersion  = 'beta'
                ErrorAction = 'Stop'
            }
            $settings = @(Invoke-MtGraphRequest @settingsParams)
            @($settings | Where-Object {
                    $definitionId = "$($_.settingInstance.settingDefinitionId)"
                    ($definitionId -like 'device_vendor_msft_policy_config_defender_*' -and
                    $definitionId -notlike 'device_vendor_msft_policy_config_defender_attacksurfacereduction*' -and
                    $definitionId -notlike 'device_vendor_msft_policy_config_defender_*controlledfolderaccess*') -or
                    $definitionId -like 'device_vendor_msft_defender_configuration_*'
                }).Count -gt 0
        })

    return @{
        ConfigurationPolicies = $configPolicies
        SupplementalPolicies  = $supplementalPolicies
        TotalCount            = $configPolicies.Count + $supplementalPolicies.Count
        PolicyFiltering       = $PolicyFiltering
    }
}
