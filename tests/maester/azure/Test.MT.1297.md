Verifies that every Microsoft Sentinel workspace has active analytics rules enabled spanning at least 6 distinct MITRE ATT&CK tactics (configurable via `MinimumMitreTactics`).

Ingesting telemetry into Microsoft Sentinel without active analytics rules leaves threats undetected across the attack lifecycle.

#### Remediation action

1. Open **[Microsoft Sentinel](https://portal.azure.com/#blade/HubsExtension/BrowseResourceBlade/resourceType/microsoft.securityinsightsarg%2Fsentinel)** and select each non-compliant workspace.
2. Navigate to **Content management** > **Content hub** to install solutions matching your connected data sources.
3. Open **Configuration** > **Analytics** > **Rule templates** and enable Scheduled, NRT, Fusion, and Microsoft security incident creation rules.
4. Review **Threat management** > **MITRE ATT&CK** to identify uncovered tactics.

#### Related links

* [Detect threats with Microsoft Sentinel analytics rules](https://learn.microsoft.com/azure/sentinel/detect-threats-built-in)
* [Understand security coverage by the MITRE ATT&CK framework](https://learn.microsoft.com/azure/sentinel/mitre-coverage)

<!--- Results --->
%TestResult%
