Adding an account to a privileged group is the most direct way to take over a domain, and attackers often add an account only briefly. Active Directory keeps replication metadata for each member of a group, including members removed recently, with the time of the change and the domain controller where it was made.

This check reads that history for every privileged group (the groups Active Directory protects, and those in `ADSEC.ExtraTier0Sids`) and lists the members added or removed within the change window. Members whose accounts have since been deleted are shown as "name (deleted date)": with the Active Directory Recycle Bin, a deleted account's membership is kept, inactive, so the check reports when it was added and when the account was deleted. Reading deleted accounts needs administrator rights; without them the dates are approximate and the result says so.The window is set with `ADSEC.ChangeWindowDays` (30 days by default). A change found here is not necessarily malicious: confirm each one against your change records, then exclude reviewed objects with `ADSEC.Exclusions` or wait for them to leave the window.

#### Remediation action

1. Confirm each change with the person responsible for it and your change records.
2. For an unexpected addition, remove the member, reset its password, and investigate what it did while privileged (security event 4728, 4732 or 4756 on the originating domain controller records who made the change).
3. Consider a privileged access management tool that grants membership for a limited time and records why.

#### Related links
- [Microsoft Learn: ms-DS-Repl-Value-Meta-Data attribute](https://learn.microsoft.com/windows/win32/adschema/a-msds-replvaluemetadata)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
