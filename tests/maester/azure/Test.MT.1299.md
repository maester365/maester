Verifies that every Microsoft Sentinel workspace has both User and Entity Behavior Analytics (UEBA) and at least one Threat Intelligence data connector enabled.

UEBA surfaces peer-group anomalies and compromised-account behavior across sign-in and audit logs, while Threat Intelligence connectors enrich raw telemetry with known attacker indicators.

#### Remediation action

1. Open **[Microsoft Sentinel](https://portal.azure.com/#blade/HubsExtension/BrowseResourceBlade/resourceType/microsoft.securityinsightsarg%2Fsentinel)** and select each non-compliant workspace.
2. Navigate to **Configuration** > **Settings** > **Entity behavior analytics**, enable UEBA, and select core data sources (AuditLogs, SigninLogs, AzureActivity, SecurityEvent).
3. Navigate to **Configuration** > **Data connectors** and enable **Microsoft Defender Threat Intelligence** and/or **Threat Intelligence - TAXII** or **Upload Indicators API**.

#### Related links

* [Enable Entity behavior analytics (UEBA) in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/enable-entity-behavior-analytics)
* [Threat intelligence integration in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/understand-threat-intelligence)

<!--- Results --->
%TestResult%
