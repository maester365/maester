Verifies that Microsoft Sentinel has both User and Entity Behavior Analytics (UEBA) and at least one Threat Intelligence data connector enabled.

Threat intelligence matching and behavioral anomaly detection enrich raw logs with attacker indicators and peer-group context, supporting SOC-CMM Technology (Threat Intelligence & Analytics) maturity Level 3.

#### Remediation action

1. Open **Microsoft Sentinel** and navigate to **Configuration** > **Settings** > **Entity behavior analytics**, then enable UEBA and select core data sources (AuditLogs, SigninLogs, AzureActivity, SecurityEvent).
2. Navigate to **Configuration** > **Data connectors** and enable **Microsoft Defender Threat Intelligence** and/or **Threat Intelligence - TAXII** / **Upload Indicators API**.
3. Enable the built-in **TI Map** analytics rule templates to correlate indicators against telemetry.

#### Related links

* [Enable Entity behavior analytics (UEBA) in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/enable-entity-behavior-analytics)
* [Threat intelligence integration in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/understand-threat-intelligence)

<!--- Results --->
%TestResult%
