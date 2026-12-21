Two accounts cannot have the same `sAMAccountName`, but they can have names that look identical: one with a zero-width space added, an unusual space, or a Cyrillic or Greek letter in place of the Latin one ("Аdministrator" with a Cyrillic А). Such a look-alike next to a real privileged account or group is a strong sign that someone is trying to hide an account in plain sight, or to trick administrators into granting it rights.

This check compares every user, group and computer `sAMAccountName` after removing invisible characters, making all spaces ordinary, folding compatibility forms (Unicode NFKC) and common Cyrillic and Greek look-alike letters, and ignoring case. Names that then match are listed, each with the names it looks like; hidden characters are shown as [U+XXXX]. Look-alikes from scripts other than Cyrillic and Greek are not all detected.

#### Remediation action

1. Find out which of the look-alike objects is the real one, and who created the other.
2. Disable and investigate the look-alike, including any group memberships and permissions granted to it.

#### Related links

- [Unicode Technical Standard 39: Unicode Security Mechanisms](https://www.unicode.org/reports/tr39/)
- [MITRE ATT&CK: Masquerading (T1036)](https://attack.mitre.org/techniques/T1036/)

<!--- Results --->
%TestResult%
