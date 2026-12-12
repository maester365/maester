Validates attested qualitative controls for the **SOC-CMM Process domain** (incident response runbooks, detection engineering lifecycle, and tabletop/purple-team exercises) from `SocCmm.AttestationPath`.

Automated process evidence (Sentinel Repositories detection-as-code in `SOC.1006` and incident classification hygiene in `SOC.2003`) is evaluated alongside these attestations in the `SOC.3004` maturity summary.

#### Remediation action

1. Maintain `CMM.PRC.*` controls in your `SocCmm.AttestationPath` JSON file with current review dates and links to SOPs and exercise after-action reports.
2. Refresh attestations at least every `SocCmm.AttestationMaxAgeDays` (default 90 days).

#### Related links

* [SOC-CMM Capability Maturity Model](https://www.soc-cmm.com/)

<!--- Results --->
%TestResult%
