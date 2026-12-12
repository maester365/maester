Tracks how much log telemetry Microsoft Sentinel receives and processes week over week (billable GB, usage batches, and top tables) and alerts on sudden collector drops or anomalous ingestion spikes.

A sudden drop in ingestion often signals broken connectors, expired credentials, or impaired logging (`T1685.002`), whereas an unexpected spike can indicate verbose misconfiguration, attack noise, or budget overrun. Configure `SocCmm.HistoryPath` to accumulate multi-week trends across scheduled runs.

#### Remediation action

1. Review the **Top tables by weekly volume** table in the results to identify which `DataType` drove the drop or spike.
2. For drops, inspect **Microsoft Sentinel** > **Data connectors** and query `SentinelHealth` for failed ingestion jobs or DCR errors.
3. For spikes, run Microsoft Sentinel **SOC Optimization** and evaluate ingestion-time DCR transformations or Basic/Auxiliary log tiers for verbose sources.
4. Tune `SocCmm.MaxIngestionDropPct` and `SocCmm.MaxIngestionSpikePct` in `maester-config.json` to fit your normal seasonal variance.

#### Related links

* [Monitor Microsoft Sentinel data ingestion and costs](https://learn.microsoft.com/azure/sentinel/billing-monitor-costs)
* [Optimize your security operations in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/soc-optimization-overview)

<!--- Results --->
%TestResult%
