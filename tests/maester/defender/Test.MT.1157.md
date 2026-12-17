Checks that the average CPU load factor is configured between 20-30% in the assigned Microsoft Defender Antivirus policies. The range can be changed with the `MinimumCpuLoadFactorPercent` and `MaximumCpuLoadFactorPercent` parameters (5 to 99 percent each). A value of 0 or 100 is the same as turning CPU throttling off, so the test never accepts either.

Inappropriate CPU load settings may impact system performance or reduce scan effectiveness, leaving endpoints vulnerable to threats.

#### Remediation action:

1. Open [Microsoft Endpoint Manager](https://endpoint.microsoft.com) > **Endpoint Security** > **Antivirus**
2. Edit the relevant Microsoft Defender Antivirus policy
3. Set **Average CPU Load Factor** to a value within the range the test checks (20-30% by default). Don't use 0 or 100: either value turns CPU throttling off.

If your antivirus settings are split across several policies, this setting only needs to be set in one of them, as long as that policy is assigned to every device that needs it. No other assigned policy should set a different value: Intune does not merge this setting, so a device that receives both values may end up with either one, or none. A Windows security baseline or settings catalog policy that sets it counts as one of these policies. Maester doesn't read older template-based security baselines, and it skips this check when no Defender Antivirus policy is assigned, even if a baseline sets the value.

#### Related links

- [Policy merge and conflicts for Antivirus policy settings](https://learn.microsoft.com/intune/device-configuration/endpoint-security/antivirus#policy-merge-for-settings)
- [Configure Microsoft Defender Antivirus](https://learn.microsoft.com/microsoft-365/security/defender-endpoint/configure-microsoft-defender-antivirus-features)
- [Avg CPU Load Factor setting in Intune (0 or 100 turns CPU throttling off)](https://learn.microsoft.com/defender-endpoint/use-intune-config-manager-microsoft-defender-antivirus#avg-cpu-load-factor)
- [Microsoft Endpoint Manager](https://endpoint.microsoft.com)

<!--- Results --->
%TestResult%
