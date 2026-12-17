Verify that sample submission consent is configured to send safe samples automatically, or to send all samples automatically. "Always prompt" and "Never send" fail.

Restricted sample submission reduces threat intelligence and protection quality.

#### Remediation action:

1. Open [Microsoft Endpoint Manager](https://endpoint.microsoft.com) > **Endpoint Security** > **Antivirus**
2. Edit the relevant Microsoft Defender Antivirus policy
3. Set **Submit Samples Consent** to **Send safe samples automatically** (or **Send all samples automatically**)

If your antivirus settings are split across several policies, this setting only needs to be set in one of them, as long as that policy is assigned to every device that needs it. No other assigned policy should set a different value: Intune does not merge this setting, so a device that receives both values may end up with either one, or none. A Windows security baseline or settings catalog policy that sets it counts as one of these policies. Maester doesn't read older template-based security baselines, and it skips this check when no Defender Antivirus policy is assigned, even if a baseline sets the value.

#### Related links

- [Policy merge and conflicts for Antivirus policy settings](https://learn.microsoft.com/intune/device-configuration/endpoint-security/antivirus#policy-merge-for-settings)
- [Configure Microsoft Defender Antivirus](https://learn.microsoft.com/microsoft-365/security/defender-endpoint/configure-microsoft-defender-antivirus-features)
- [Microsoft Endpoint Manager](https://endpoint.microsoft.com)

<!--- Results --->
%TestResult%
