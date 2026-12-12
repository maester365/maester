Verifies that a Microsoft Sentinel Log Analytics workspace is provisioned and that all required core security tables have actively ingested logs within the configured freshness threshold.

Gaps or silent failures in log ingestion leave security operations teams blind to attacker activity and break downstream analytics rules. Aligns with Microsoft Sentinel SOC Optimization guidance and the SOC-CMM Technology domain (SIEM & Log Collection).

#### Remediation action

1. Open the **Microsoft Sentinel** portal and select your workspace.
2. Navigate to **Configuration** > **Data connectors** and verify connectors for Microsoft Entra ID, Microsoft Defender XDR, and Azure Activity are enabled and healthy.
3. Check **Monitoring** > **Health** (the `SentinelHealth` table) to diagnose stalled data collection rules or expired connector credentials.
4. Customize `SocCmm.RequiredTables` and `SocCmm.MaxStaleHours` in `maester-config.json` to match your environment's required telemetry sources.

#### Related links

* [Monitor the health of your Microsoft Sentinel data connectors](https://learn.microsoft.com/azure/sentinel/monitor-data-connector-health)
* [Microsoft Sentinel best practices](https://learn.microsoft.com/azure/sentinel/best-practices)

<!--- Results --->
%TestResult%
