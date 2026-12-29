Unicode has characters that take up no space (zero-width spaces and joiners), characters that reverse the direction of text, and spaces that look like an ordinary space but are different characters. In an account or group name they are invisible in most tools, so an attacker can create a group that looks exactly like "Domain Admins", or an account that looks like an administrator's, and hope it is trusted or overlooked in reviews. They also appear by accident, pasted in from documents.

This check lists users, groups and computers whose `name`, `sAMAccountName`, `displayName`, `userPrincipalName` or any `servicePrincipalName` contains format characters (such as U+200B zero-width space or U+202E right-to-left override), control characters, or spaces other than the ordinary space. In the table, hidden characters are shown as [U+XXXX]. Objects that look like another object are reported separately by `ADSEC.9012`.

#### Remediation action

1. Rename each object without the hidden characters, after checking it is not a look-alike of another object.
2. Investigate objects created to look like privileged ones.

#### Related links

- [Unicode Technical Standard 39: Unicode Security Mechanisms](https://www.unicode.org/reports/tr39/)
- [MITRE ATT&CK: Masquerading (T1036)](https://attack.mitre.org/techniques/T1036/)

<!--- Results --->
%TestResult%
