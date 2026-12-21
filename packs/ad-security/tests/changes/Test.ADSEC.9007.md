SID history is written during domain migrations, and otherwise almost never. A change outside a planned migration can mean someone is giving an account extra rights (see `ADSEC.9006`).

This check lists accounts that still have SID history and whose `sIDHistory` changed within the change window, with the domain controller where the change was made.The window is set with `ADSEC.ChangeWindowDays` (30 days by default). A change found here is not necessarily malicious: confirm each one against your change records, then exclude reviewed objects with `ADSEC.Exclusions` or wait for them to leave the window.

#### Remediation action

1. Confirm each change belongs to a planned migration.
2. Otherwise, check which SIDs were added (`ADSEC.9006` shows the dangerous ones), remove them, and investigate who wrote them.

#### Related links

- [Microsoft Learn: SID-History attribute](https://learn.microsoft.com/windows/win32/adschema/a-sidhistory)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1937)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)- [Microsoft Learn: ms-DS-Repl-Attribute-Meta-Data attribute](https://learn.microsoft.com/windows/win32/adschema/a-msds-replattributemetadata)

<!--- Results --->
%TestResult%
