Administrative accounts should be used only for administration. An email address on a Tier 0 account usually means it has a mailbox and is used to read mail, where phishing messages and malicious attachments run with the account's privileges. The ASD ISM (ISM-1175) says privileged accounts should be prevented from using email, the internet and web services.

This check lists enabled Tier 0 user accounts with `mail` set. The attribute alone does not prove a mailbox exists, but it is a good sign of one, and Exchange and Microsoft 365 synchronisation use it.

#### Remediation action

1. Give each administrator a separate, unprivileged account for mail and everyday work.
2. Remove the mailbox and clear `mail` on the administrative account; if alerts must be delivered, send them to the administrator's normal account.

#### Related links

- [ASD Information Security Manual (ISM-1175)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [MITRE ATT&CK: Phishing (T1566)](https://attack.mitre.org/techniques/T1566/)

<!--- Results --->
%TestResult%
