Computes an overall five-domain **SOC-CMM** maturity scorecard (**Business, People, Process, Technology, Services**) on a 0.0–5.0 scale by combining live Microsoft Sentinel and Defender telemetry with optional quarterly attestations, and embeds an HTML **SOC-CMM & Weekly Metrics** dashboard in the Maester report.

* **Technology & Services** are scored automatically from Sentinel ingestion, retention, analytics/MITRE coverage, automation rules, Threat Intelligence/UEBA, Defender XDR sync, Defender for Cloud plans, and weekly FPR/MTTA/SOAR KPIs.
* **Process** combines automated detection-as-code (`sourceControls`) and incident hygiene with attested runbook and exercise controls.
* **Business & People** are scored from `SocCmm.AttestationPath` when configured.

#### Remediation action

1. Address failing automated controls in `SOC.1001`–`SOC.2003` to raise Technology, Services, and Process scores.
2. Configure `SocCmm.AttestationPath` (starting from `packs/soc-cmm/examples/soc-cmm-attestations.sample.json`) to include Business, People, and qualitative Process controls in the scorecard.
3. Configure `SocCmm.HistoryPath` to retain weekly snapshots and render multi-week trends in the embedded dashboard.

#### Related links

* [SOC-CMM Capability Maturity Model](https://www.soc-cmm.com/)
* [Microsoft Sentinel best practices](https://learn.microsoft.com/azure/sentinel/best-practices)

<!--- Results --->
%TestResult%
