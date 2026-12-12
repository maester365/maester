Verifies that the Microsoft Sentinel Log Analytics workspace retains interactive security logs for at least 90 days (configurable via `SocCmm.MinRetentionDays`).

Microsoft Sentinel provides 90 days of interactive retention at no extra data retention charge. Shorter retention windows restrict incident response investigations and threat hunting across typical attacker dwell times.

#### Remediation action

1. Open the **Azure portal** and navigate to your **Log Analytics workspace** hosting Microsoft Sentinel.
2. Select **Settings** > **Usage and estimated costs** > **Data Retention**.
3. Set the interactive retention slider to at least **90 days** (or your regulatory minimum) and click **OK**.
4. Configure long-term archive retention policies on high-value tables under **Settings** > **Tables** for compliance needs beyond 90 days.

#### Related links

* [Manage data retention in a Log Analytics workspace](https://learn.microsoft.com/azure/azure-monitor/logs/data-retention-configure)
* [Configure data retention and archive policies in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/data-retention)

<!--- Results --->
%TestResult%
