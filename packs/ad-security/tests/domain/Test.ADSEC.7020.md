LDAP query policies (`CN=Query-Policies` in the configuration partition) can hold an IP deny list (`lDAPIPDenyList`) that domain controllers using the policy apply to LDAP clients. The feature is old and rarely used. An entry nobody can explain may have been added to stop a monitoring, backup or security tool from reading the directory, or may be a leftover that breaks something later.

This check lists query policies with a deny list, and shows each entry as an address and mask where it has that form.

#### Remediation action

1. Confirm each entry with its owner.
2. Remove entries that are not needed, for example with `ntdsutil` (`LDAP policies`, `Show IP Deny List`, `Delete <index>`, `Commit Changes`) or by clearing `lDAPIPDenyList` on the query policy object.
3. Block unwanted LDAP clients with a firewall instead.

#### Related links

- [Microsoft Learn: How to view and set LDAP policy in Active Directory by using Ntdsutil.exe](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/view-set-ldap-policy-using-ntdsutil)
- [MITRE ATT&CK: Disable or Modify Tools (T1685)](https://attack.mitre.org/techniques/T1685/)

<!--- Results --->
%TestResult%
