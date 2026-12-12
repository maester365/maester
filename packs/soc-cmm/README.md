# SOC Operations & SOC-CMM Maester Pack

This Maester Pack (`maester.soc-cmm`, code `SOC`) adds three integrated capabilities to Maester:

1. **Microsoft Sentinel & Defender guidance checks (`SOC.1001`–`SOC.1008`)** — validates Sentinel log ingestion freshness, interactive retention, analytics rule health and MITRE ATT&CK coverage, SOAR automation rules, Threat Intelligence & UEBA, Sentinel Repositories (detection-as-code), Defender XDR bi-directional integration, and Defender for Cloud plan enablement.
2. **Week-over-week SOC operational telemetry (`SOC.2001`–`SOC.2003`)** — queries Sentinel Log Analytics (`Usage`, `SecurityAlert`, `SecurityIncident`) over a 14-day window to track billable GB ingested, log counts, alerts created, incidents opened/closed, open backlog, False Positive Rate (FPR), median MTTA/MTTR, classification hygiene, and SOAR automation rate week over week. Optional weekly snapshot persistence (`SocCmm.HistoryPath`) enables multi-week trend tables.
3. **SOC-CMM maturity assessment (`SOC.3001`–`SOC.3004`)** — evaluates all five SOC-CMM domains (**Business, People, Process, Technology, Services**) on a 0.0–5.0 scale by combining automated Sentinel/Defender/metric checks with quarterly attested Business, People, and qualitative Process controls (`SocCmm.AttestationPath`), and embeds an interactive HTML **SOC-CMM & Weekly Metrics** dashboard in the Maester report.

## Quick start

```powershell
Connect-Maester -Service Graph, Azure

# Run the SOC pack alone
Invoke-Maester -Pack SOC -SkipBuiltIn

# Or run alongside Maester's built-in Microsoft Defender checks
Invoke-Maester -Pack SOC -Product defender
```

## Configuration

The pack auto-discovers your Microsoft Sentinel Log Analytics workspace via Azure Resource Graph when `SocCmm.WorkspaceId` is empty. To pin a specific workspace or customize thresholds, add settings under `GlobalSettings` in `maester-config.json`:

```json
{
  "Packs": [
    { "Id": "maester.soc-cmm", "Enabled": true }
  ],
  "GlobalSettings": {
    "SocCmm.WorkspaceId": "<log-analytics-workspace-guid>",
    "SocCmm.SubscriptionId": "<subscription-id>",
    "SocCmm.ResourceGroup": "rg-secops-prod",
    "SocCmm.WorkspaceName": "law-sentinel-prod",
    "SocCmm.MinRetentionDays": 90,
    "SocCmm.MaxIngestionDropPct": 30,
    "SocCmm.MaxIngestionSpikePct": 50,
    "SocCmm.MaxFalsePositivePct": 35,
    "SocCmm.MaxHighSeverityMttaMinutes": 30,
    "SocCmm.AttestationPath": "./soc-cmm-attestations.json",
    "SocCmm.HistoryPath": "./soc-history",
    "SocCmm.TargetMaturityLevel": 3
  }
}
```

See [examples/soc-cmm-attestations.sample.json](examples/soc-cmm-attestations.sample.json) for a starter SOC-CMM attestation file.

## Required permissions

* **Azure RBAC (read-only):** `Microsoft Sentinel Reader`, `Log Analytics Reader`, `Security Reader`
* **Microsoft Graph (read-only):** `SecurityAlert.Read.All`, `SecurityEvents.Read.All`, `SecurityIncident.Read.All`
