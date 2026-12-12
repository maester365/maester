Validates attested controls for the **SOC-CMM Business domain** (SOC charter, customer SLAs, and governance/risk alignment) from `SocCmm.AttestationPath`.

Because governance and charter decisions cannot be read directly from cloud APIs, this check enforces time-boxed quarterly attestation with evidence links so maturity claims remain current and auditable.

#### Remediation action

1. Copy `packs/soc-cmm/examples/soc-cmm-attestations.sample.json` into your configuration repository and point `SocCmm.AttestationPath` at it in `maester-config.json`.
2. Review each Business domain control (`CMM.BUS.*`) at least every `SocCmm.AttestationMaxAgeDays` (default 90 days), update `lastReviewed`, and attach current `evidenceUrl` links.

#### Related links

* [SOC-CMM Capability Maturity Model](https://www.soc-cmm.com/)

<!--- Results --->
%TestResult%
