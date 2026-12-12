Verifies that closed Sentinel incidents have an explicit classification (`TruePositive`, `BenignPositive`, or `FalsePositive`) at or above `SocCmm.MinIncidentClassifiedPct` and that SOAR automation rules or playbooks participate in at least `SocCmm.MinAutomationRatePct` of weekly incidents.

Consistent incident classification is required to compute accurate False Positive Rates and drive detection tuning; automation participation measures progression from manual Level 2 triage toward Level 3–4 orchestrated operations under SOC-CMM Process and Services domains.

#### Remediation action

1. Require analysts to select a classification and closing reason for every closed Sentinel and Defender XDR incident (avoid leaving incidents as `Undetermined`).
2. Add Sentinel automation rules to automatically enrich, tag, assign, or auto-close recurring benign alerts.
3. Tune `SocCmm.MinIncidentClassifiedPct` and `SocCmm.MinAutomationRatePct` in `maester-config.json` to match your SOC maturity target.

#### Related links

* [Investigate incidents with Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/investigate-incidents)
* [Automate threat response in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/automation)

<!--- Results --->
%TestResult%
