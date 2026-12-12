Verifies that Microsoft Sentinel has active analytics rules enabled and that those rules span at least the configured minimum number of MITRE ATT&CK tactics (`SocCmm.MinMitreTactics`, default `6`).

Ingesting logs without active analytics rules leaves threats undetected. Broad MITRE ATT&CK tactic coverage aligns with Microsoft Sentinel SOC Optimization recommendations and SOC-CMM Technology (Security Analytics) Level 3.

#### Remediation action

1. Open **Microsoft Sentinel** and navigate to **Content management** > **Content hub** to install solutions matching your connected data sources.
2. Navigate to **Configuration** > **Analytics** > **Rule templates** and enable high-fidelity Scheduled, NRT, Fusion, and Microsoft security incident creation rules.
3. Review **Threat management** > **MITRE ATT&CK** to identify uncovered tactics and prioritize new detection rules.

#### Related links

* [Detect threats with Microsoft Sentinel analytics rules](https://learn.microsoft.com/azure/sentinel/detect-threats-built-in)
* [Understand security coverage by the MITRE ATT&CK framework](https://learn.microsoft.com/azure/sentinel/mitre-coverage)

<!--- Results --->
%TestResult%
