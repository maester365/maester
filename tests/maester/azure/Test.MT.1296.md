Verifies that every Microsoft Sentinel Log Analytics workspace and its core security tables retain interactive logs for at least 90 days, checking both workspace defaults and explicit table-level retention overrides.

Microsoft Sentinel includes 90 days of interactive retention at no extra data retention charge. Shorter retention windows—including per-table overrides on high-value tables such as `AuditLogs` or `SigninLogs`—limit incident response investigations and threat hunting across attacker dwell times.

#### Remediation action

1. Open the **[Azure portal](https://portal.azure.com/#view/HubsExtension/BrowseResource/resourceType/Microsoft.OperationalInsights%2Fworkspaces)** and select each non-compliant Log Analytics workspace hosting Microsoft Sentinel.
2. Navigate to **Settings** > **Usage and estimated costs** > **Data Retention** and set interactive retention to at least **90 days**.
3. Open **Settings** > **Tables**, review any core security tables with explicit overrides shorter than **90 days**, and raise their interactive retention or revert them to inherit the workspace default.

#### Related links

* [Manage data retention in a Log Analytics workspace](https://learn.microsoft.com/azure/azure-monitor/logs/data-retention-configure)
* [Configure data retention and archive policies in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/data-retention)

<!--- Results --->
%TestResult%
