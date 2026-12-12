Validates attested controls for the **SOC-CMM People domain** (analyst roles & hierarchy, SC-200/KQL training & skills, and staffing/shift coverage) from `SocCmm.AttestationPath`.

#### Remediation action

1. Maintain `CMM.PPL.*` controls in your `SocCmm.AttestationPath` JSON file with owner, maturity score, review date, and links to your RACI, training matrix, and shift roster.
2. Refresh attestations at least every `SocCmm.AttestationMaxAgeDays` (default 90 days).

#### Related links

* [SOC-CMM Capability Maturity Model](https://www.soc-cmm.com/)

<!--- Results --->
%TestResult%
