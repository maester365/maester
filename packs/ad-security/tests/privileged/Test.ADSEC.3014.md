In a domain, the built-in Distributed COM Users and Performance Log Users groups apply to the domain controllers. Members of Distributed COM Users can start and use DCOM objects on domain controllers remotely; members of Performance Log Users can schedule performance logging, which can also be abused through DCOM. Both groups widen the ways to run code on a domain controller and are rarely needed.

This check lists direct members of both groups.

#### Remediation action

1. Find out why each member was added (often monitoring tools).
2. Remove members that do not need it, and prefer tools that work with read-only or Event Log Readers rights:
   ```powershell
   Remove-ADGroupMember -Identity 'Distributed COM Users' -Members <sAMAccountName>
   ```

#### Related links

- [Microsoft Learn: Active Directory security groups](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups)
- [MITRE ATT&CK: Remote Services: Distributed Component Object Model (T1021.003)](https://attack.mitre.org/techniques/T1021/003/)

<!--- Results --->
%TestResult%
