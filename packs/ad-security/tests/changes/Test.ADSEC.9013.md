New accounts, groups, OUs, GPOs, trusts and password policies are everyday changes, but each is also something an attacker creates to keep access: a spare account, a group to hide a membership in, a GPO to run code on many computers, a trust to another forest. A short list of what was created recently makes those easy to spot among the expected changes.

This check lists users, computers, managed service accounts, groups, OUs, GPOs, trusts and fine-grained password policies created within the change window, newest first. `ADSEC.9003` lists the new accounts that are already Tier 0. In a large domain this list is long: use it with a short window, or rely on your provisioning records and exclude what they explain. The window is set with `ADSEC.ChangeWindowDays` (30 days by default). A change found here is not necessarily malicious: confirm each one against your change records, then exclude reviewed objects with `ADSEC.Exclusions` or wait for them to leave the window.

#### Remediation action

1. Match each object to a change record or a provisioning process.
2. Investigate, and if needed disable or delete, objects nobody can explain, including who created them (security events 4720, 4727, 4741 and 5137 on the domain controllers).

#### Related links

- [MITRE ATT&CK: Create Account: Domain Account (T1136.002)](https://attack.mitre.org/techniques/T1136/002/)
- [MITRE ATT&CK: Domain or Tenant Policy Modification (T1484)](https://attack.mitre.org/techniques/T1484/)

<!--- Results --->
%TestResult%
