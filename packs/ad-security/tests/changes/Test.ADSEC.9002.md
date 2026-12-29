An attacker who adds an account to a privileged group, uses it, and removes it again leaves little trace in a point-in-time review of group membership. Removed members stay in the group's replication metadata, with the time they were added and removed, until the tombstone lifetime has passed (180 days by default).

This check lists members whose membership of a privileged group ended within 48 hours of being added, where it ended within the change window: either they were removed, or their account was deleted (a common way to clean up after an attack). Reading deleted accounts needs administrator rights; without them, deleted members cannot be timed and the result says how many there were. Legitimate short-lived memberships exist (a privileged access management tool, or an administrator correcting a mistake); confirm each.The window is set with `ADSEC.ChangeWindowDays` (30 days by default). A change found here is not necessarily malicious: confirm each one against your change records, then exclude reviewed objects with `ADSEC.Exclusions` or wait for them to leave the window.

#### Remediation action

1. Find who made each change (security events 4728/4729, 4732/4733 or 4756/4757 on the domain controllers) and why.
2. If it was not expected, treat the account as compromised: reset its password, review its activity during the membership, and look for persistence it may have left (for example `ADSEC.4002`, `ADSEC.4007` and `ADSEC.9004`).

#### Related links
- [Microsoft Learn: ms-DS-Repl-Value-Meta-Data attribute](https://learn.microsoft.com/windows/win32/adschema/a-msds-replvaluemetadata)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
