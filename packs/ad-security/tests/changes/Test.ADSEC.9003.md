A new account that is already privileged is either a planned change (a new administrator, a new domain controller) or a sign that someone has created a back door. Attackers who reach Domain Admin often create an account of their own to keep access.

This check lists Tier 0 accounts (members of the groups Active Directory protects, the domain controllers and any SIDs in `ADSEC.ExtraTier0Sids`) created within the change window.The window is set with `ADSEC.ChangeWindowDays` (30 days by default). A change found here is not necessarily malicious: confirm each one against your change records, then exclude reviewed objects with `ADSEC.Exclusions` or wait for them to leave the window.

#### Remediation action

1. Confirm each account with its owner and your change records.
2. Disable and investigate accounts nobody can explain, including who created them (security event 4720 on the domain controllers).

#### Related links

- [MITRE ATT&CK: Create Account: Domain Account (T1136.002)](https://attack.mitre.org/techniques/T1136/002/)

<!--- Results --->
%TestResult%
