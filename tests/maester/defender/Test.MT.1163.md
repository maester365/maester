Checks that the signature update interval is configured between 1-4 hours in the assigned Microsoft Defender Antivirus policies. The range can be changed with the `MinimumSignatureUpdateIntervalHours` and `MaximumSignatureUpdateIntervalHours` parameters (1 to 24 hours each).

Infrequent signature updates reduce detection of the latest threats, leaving endpoints vulnerable to newly discovered malware and exploits.

#### Remediation action:

1. Open [Microsoft Endpoint Manager](https://endpoint.microsoft.com) > **Endpoint Security** > **Antivirus**
2. Edit the relevant Microsoft Defender Antivirus policy
3. Set **Signature Update Interval** to a value within the range the test checks (1-4 hours by default)

If your antivirus settings are split across several policies, this setting only needs to be set in one of them, as long as that policy is assigned to every device that needs it. No other assigned policy should set a different value: Intune does not merge this setting, so a device that receives both values may end up with either one, or none. A Windows security baseline or settings catalog policy that sets it counts as one of these policies. Maester doesn't read older template-based security baselines, and it skips this check when no Defender Antivirus policy is assigned, even if a baseline sets the value.

#### Related links

- [Policy merge and conflicts for Antivirus policy settings](https://learn.microsoft.com/intune/device-configuration/endpoint-security/antivirus#policy-merge-for-settings)
- [Configure Microsoft Defender Antivirus](https://learn.microsoft.com/microsoft-365/security/defender-endpoint/configure-microsoft-defender-antivirus-features)
- [Microsoft Endpoint Manager](https://endpoint.microsoft.com)

<!--- Results --->
%TestResult%
