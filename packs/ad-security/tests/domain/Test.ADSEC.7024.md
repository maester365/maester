The November 2021 security updates (CVE-2021-42291) added two protections to domain controllers: extra authorization checks when an object is created over LDAP, and a limit on the implicit rights the owner of an object has over it. Together they stop a user who may create computer accounts from setting attributes on them that lead to privilege escalation. Each can be turned off by setting a `dSHeuristics` character to 2: character 28 (`AttributeAuthorizationOnLDAPAdd`) and character 29 (`BlockOwnerImplicitRights`). Newer domain controllers also refuse to read or write confidential attributes over unencrypted connections; character 31 (`DisableConfidentialAttributeEncryptionRequirements`) turns that off for searches, changes or adds.

The forest-wide `dSHeuristics` value is stored on `CN=Directory Service,CN=Windows NT,CN=Services` in the configuration partition. Each character position controls one behaviour.

This check fails when character 28 or 29 is 2, or character 31 is not 0. ANSSI rates these settings at its second level; it asks for 28 and 29 to be set to 1 explicitly to reach its highest level, which the result notes.

#### Remediation action

1. Find out why the setting was changed (usually an application that failed after the 2021 updates), and fix the application instead.
2. Set the characters back (28 and 29 to 1, 31 to 0), keeping the other characters as they are. Character 10 must be 1, character 20 must be 2 and character 30 must be 3 when the value is that long. For example, ANSSI's suggested value `0000000001000000000200000001130` sets every other field to its default.

#### Related links

- [Microsoft Support: KB5008383, Active Directory permissions updates (CVE-2021-42291)](https://support.microsoft.com/topic/kb5008383-active-directory-permissions-updates-cve-2021-42291-536d5555-ffba-4248-a60e-d6cbc849cde1)
- [Microsoft Learn: dSHeuristics (MS-ADTS 6.1.1.2.4.1.2)](https://learn.microsoft.com/openspecs/windows_protocols/ms-adts/e5899be4-862e-496f-9a38-33950617d2c5)
- [ANSSI Active Directory checklist: dangerous dSHeuristics settings (vuln_dsheuristics_bad)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dsheuristics_bad)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
