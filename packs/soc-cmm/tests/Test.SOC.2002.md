Tracks week-over-week SOC alert volume, incident creation and closure, open backlog, False Positive Rate (FPR), Mean Time to Acknowledge (MTTA), and Mean Time to Respond (MTTR) from Microsoft Sentinel (`SecurityAlert` and `SecurityIncident`).

Tracking these operational KPIs week over week provides objective evidence for the SOC-CMM **Services** domain and the SOC-CMM Metrics Suite, exposing alert fatigue, detection drift, and triage bottlenecks early.

#### Remediation action

1. If **False Positive Rate** exceeds `SocCmm.MaxFalsePositivePct`, identify top false-positive analytics rules in **Microsoft Sentinel** > **Workbooks** > **Security Operations Efficiency** and tune KQL exclusions or entity thresholds.
2. If **High-severity MTTA** exceeds `SocCmm.MaxHighSeverityMttaMinutes`, review on-call alerting routes, Teams/PagerDuty notifications, and automated incident assignment rules.
3. Configure `SocCmm.HistoryPath` in `maester-config.json` to retain week-over-week historical snapshots across scheduled runs.

#### Related links

* [Measure SOC efficiency in Microsoft Sentinel](https://learn.microsoft.com/azure/sentinel/security-operations-efficiency-workbook)
* [SOC-CMM Capability Maturity Model](https://www.soc-cmm.com/)

<!--- Results --->
%TestResult%
