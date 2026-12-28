function Test-MtIntuneAppControl {
    <#
    .SYNOPSIS
    Ensure at least one Intune App Control for Business policy is configured.

    .DESCRIPTION
    Checks Intune Endpoint Security Application Control policies (configurationPolicies API) for
    App Control for Business (formerly WDAC) configurations.

    App Control for Business restricts which applications and drivers are allowed to run on Windows devices,
    using code integrity policies to block untrusted executables. This is one of the most effective defenses
    against malware, ransomware, and unauthorized software.

    Key settings evaluated:
    - BuildOptions: Whether built-in controls are selected or a policy XML is uploaded
    - PolicyXml: For uploaded policies, whether the XML is present and is an App Control base policy
    - AuditMode: Whether the policy is in audit mode (logging only) or enforce mode. For an uploaded XML,
      read from the Enabled:Audit Mode rule option of the XML
    - TrustAppsFromManagedInstaller: Whether apps deployed via Intune/SCCM are automatically trusted
      (the Enabled:Managed Installer rule option for an uploaded XML)
    - TrustAppsWithGoodReputation: Whether ISG (Intelligent Security Graph) reputation is used
      (the Enabled:Intelligent Security Graph Authorization rule option for an uploaded XML)

    Pass criteria:
    The test passes if at least one App Control for Business policy is **enforcing** (not audit-only) AND
    has either built-in controls selected or an uploaded XML base policy.

    Audit-only policies, and uploaded XML that is empty, unreadable or a supplemental policy, are reported but
    do not satisfy the pass criterion, because they do not block untrusted executables.

    .EXAMPLE
    Test-MtIntuneAppControl

    Returns true if at least one App Control for Business policy is configured in enforce mode.

    .LINK
    https://maester.dev/docs/commands/Test-MtIntuneAppControl
    #>
    [MaesterTest(
        Id = 'MT.1179',
        Title = 'Ensure App Control for Business is enabled.',
        Product = 'intune',
        Feature = 'endpoint-security',
        Area = 'devices',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'High',
        ImplementationCost = 'High',
        Mitre = 'T1204.002',
        Control = 'nist-800-53-r5:CM-7(5)',
        Service = 'Graph',
        License = 'INTUNE_A',
        Author = 'OfirGavish',
        Contributor = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Write-Verbose "Querying Intune App Control for Business policies..."
        $appControlPolicies = @(Invoke-MtGraphRequest -RelativeUri "deviceManagement/configurationPolicies?`$filter=templateReference/templateFamily eq 'endpointSecurityApplicationControl'&`$select=id,name,description,templateReference" -ApiVersion beta)

        Write-Verbose "Found $($appControlPolicies.Count) App Control policies."

        if ($appControlPolicies.Count -eq 0) {
            $testResultMarkdown = "No Endpoint Security App Control for Business policies found in Intune.`n`n"
            $testResultMarkdown += "Create an App Control policy under **Endpoint Security > Application Control** to restrict "
            $testResultMarkdown += "which applications and drivers are allowed to run on managed devices."
            Add-MtTestResultDetail -Result $testResultMarkdown
            return $false
        }

        # Setting definition IDs
        $buildOptionsId = 'device_vendor_msft_policy_config_applicationcontrolv2_buildoptions'
        $auditModeId = 'device_vendor_msft_policy_config_applicationcontrolv2_auditmode'
        $managedInstallerId = 'device_vendor_msft_policy_config_applicationcontrolv2_trustappsfrommanagedinstaller'
        $goodReputationId = 'device_vendor_msft_policy_config_applicationcontrolv2_trustappswithgoodreputation'
        # When 'XML upload' is selected, the policy XML is delivered in a simpleSettingValue child setting, and audit
        # mode, managed installer and ISG are rule options of that XML rather than Intune settings.
        $policyXmlId = 'device_vendor_msft_policy_config_applicationcontrolv2_xmlupload'

        $policyResults = [System.Collections.Generic.List[hashtable]]::new()

        foreach ($policy in $appControlPolicies) {
            Write-Verbose "Checking App Control policy: $($policy.name) ($($policy.id))"
            $settingsUri = "deviceManagement/configurationPolicies('$($policy.id)')/settings?`$expand=settingDefinitions&`$top=1000"
            $settingsResponse = @(Invoke-MtGraphRequest -RelativeUri $settingsUri -ApiVersion beta)

            $policyDetail = @{
                Name              = $policy.name
                BuildOptions      = 'Not configured'
                PolicyXml         = 'N/A'
                AuditMode         = 'Not configured'
                ManagedInstaller  = 'Not configured'
                GoodReputation    = 'Not configured'
                Enforcing         = $false
                HasActiveControl  = $false
            }

            foreach ($setting in $settingsResponse) {
                $defId = $setting.settingInstance.settingDefinitionId

                if ($defId -eq $buildOptionsId) {
                    $val = $setting.settingInstance.choiceSettingValue.value
                    $isBuiltIn = $val -like '*built_in_controls_selected'
                    $isUpload = $val -like '*upload_xml_selected'
                    if ($isBuiltIn) {
                        $policyDetail.BuildOptions = 'Built-in controls'
                        $policyDetail.HasActiveControl = $true
                    } elseif ($isUpload) {
                        $policyDetail.BuildOptions = 'XML upload'
                        # HasActiveControl is set later only if the XML is a readable base policy.
                    }
                    Write-Verbose "  BuildOptions: $($policyDetail.BuildOptions)"

                    # Child settings are nested under the build options choice
                    foreach ($child in $setting.settingInstance.choiceSettingValue.children) {
                        switch ($child.settingDefinitionId) {
                            $auditModeId {
                                $childVal = $child.choiceSettingValue.value
                                if ($childVal -like '*_enabled') {
                                    $policyDetail.AuditMode = 'Enabled (audit only)'
                                    $policyDetail.Enforcing = $false
                                } else {
                                    $policyDetail.AuditMode = 'Disabled (enforcing)'
                                    $policyDetail.Enforcing = $true
                                }
                                Write-Verbose "  AuditMode: $($policyDetail.AuditMode)"
                            }
                            $managedInstallerId {
                                $childVal = $child.choiceSettingValue.value
                                $policyDetail.ManagedInstaller = if ($childVal -like '*_enabled') { 'Enabled' } else { 'Disabled' }
                                Write-Verbose "  ManagedInstaller: $($policyDetail.ManagedInstaller)"
                            }
                            $goodReputationId {
                                $childVal = $child.choiceSettingValue.value
                                $policyDetail.GoodReputation = if ($childVal -like '*_enabled') { 'Enabled' } else { 'Disabled' }
                                Write-Verbose "  GoodReputation: $($policyDetail.GoodReputation)"
                            }
                            $policyXmlId {
                                # Uploaded App Control policy XML
                                $xmlVal = [string]$child.simpleSettingValue.value
                                if ([string]::IsNullOrWhiteSpace($xmlVal)) {
                                    $policyDetail.PolicyXml = 'Empty'
                                } else {
                                    $xmlPolicy = ConvertFrom-MtAppControlPolicyXml -Xml $xmlVal
                                    if (-not $xmlPolicy.IsValid) {
                                        $policyDetail.PolicyXml = 'Unreadable'
                                    } elseif ($xmlPolicy.PolicyType -eq 'Supplemental Policy') {
                                        $policyDetail.PolicyXml = 'Supplemental policy'
                                    } else {
                                        $policyDetail.PolicyXml = 'Base policy'
                                        if ($isUpload) { $policyDetail.HasActiveControl = $true }
                                    }
                                    if ($xmlPolicy.IsValid) {
                                        $policyDetail.AuditMode = if ($xmlPolicy.AuditMode) { 'Enabled (audit only)' } else { 'Disabled (enforcing)' }
                                        $policyDetail.Enforcing = -not $xmlPolicy.AuditMode
                                        $policyDetail.ManagedInstaller = if ($xmlPolicy.ManagedInstaller) { 'Enabled' } else { 'Disabled' }
                                        $policyDetail.GoodReputation = if ($xmlPolicy.IntelligentSecurityGraph) { 'Enabled' } else { 'Disabled' }
                                    }
                                }
                                Write-Verbose "  PolicyXml: $($policyDetail.PolicyXml)"
                            }
                        }
                    }
                }
            }

            $policyResults.Add($policyDetail)
        }

        # Pass: at least one policy with an active control AND in enforce mode.
        $enforcingActive = @($policyResults | Where-Object { $_.HasActiveControl -and $_.Enforcing })
        $hasEnforcingPolicy = $enforcingActive.Count -gt 0

        # Build result markdown
        $testResultMarkdown = "Found $($appControlPolicies.Count) App Control for Business policy/policies in Intune.`n`n"
        $testResultMarkdown += "**Pass criteria:** At least one App Control policy must be **enforcing** (audit mode disabled) AND have either built-in controls selected or an uploaded XML base policy.`n`n"
        $testResultMarkdown += "| Policy | Build Options | Policy XML | Audit Mode | Managed Installer | ISG Reputation |`n"
        $testResultMarkdown += "| --- | --- | --- | --- | --- | --- |`n"
        foreach ($p in $policyResults) {
            $testResultMarkdown += "| $($p.Name) | $($p.BuildOptions) | $($p.PolicyXml) | $($p.AuditMode) | $($p.ManagedInstaller) | $($p.GoodReputation) |`n"
        }

        if ($hasEnforcingPolicy) {
            $testResultMarkdown += "`n**Result:** Well done. $($enforcingActive.Count) App Control for Business policy/policies are configured in **enforce mode** with active controls."

            $auditOnly = @($policyResults | Where-Object { $_.HasActiveControl -and -not $_.Enforcing })
            if ($auditOnly.Count -gt 0) {
                $testResultMarkdown += "`n`n> **Note:** $($auditOnly.Count) additional policy/policies are in **Audit mode** only. "
                $testResultMarkdown += "Audit-only policies log untrusted executables but do not block them."
            }

            $inactiveUpload = @($policyResults | Where-Object { $_.BuildOptions -eq 'XML upload' -and -not $_.HasActiveControl })
            if ($inactiveUpload.Count -gt 0) {
                $testResultMarkdown += "`n`n> **Note:** $($inactiveUpload.Count) policy/policies are set to **XML upload** with an XML that is empty, unreadable or a supplemental policy."
            }

            Add-MtTestResultDetail -Result $testResultMarkdown
            return $true
        } else {
            $testResultMarkdown += "`n**Result:** No App Control for Business policy is enforcing with an active control.`n`n"
            $testResultMarkdown += "> **Risk:** Audit-only policies, and uploaded XML that is empty, unreadable or a supplemental policy, do not block untrusted executables. "
            $testResultMarkdown += "Without an enforcing App Control policy, any executable can run on managed devices, leaving them vulnerable to malware, ransomware, and unauthorized software."
            Add-MtTestResultDetail -Result $testResultMarkdown
            return $false
        }
    } catch {
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode -in @(401, 403)) {
            Add-MtTestResultDetail -SkippedBecause NotAuthorized
        } else {
            Add-MtTestResultDetail -SkippedBecause Error -SkippedError $_
        }
        return $null
    }
}
