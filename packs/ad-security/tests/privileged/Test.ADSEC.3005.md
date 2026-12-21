When an account or group joins a protected group, the SDProp process sets its `adminCount` to 1 and replaces its permissions with those of the AdminSDHolder object, with inheritance turned off. When it leaves, neither is undone. Such objects keep a hardened, non-inheriting access list, so delegated permissions on their OU (for example, password resets by the help desk) do not apply to them, and they show that the account once had administrative rights and may still have their side effects, such as cached credentials or forgotten access.

This check lists users and groups with `adminCount` set to 1 that are not Tier 0 today.

#### Remediation action

1. Confirm that the object should no longer be privileged.
2. Clear `adminCount` and turn permission inheritance back on:
   ```powershell
   Set-ADObject -Identity '<distinguished name>' -Clear adminCount
   $acl = Get-Acl -Path "AD:\<distinguished name>"; $acl.SetAccessRuleProtection($false, $true); Set-Acl -Path "AD:\<distinguished name>" -AclObject $acl
   ```
3. For a user, reset its password, since it may have been used while it was privileged.

#### Related links

- [Microsoft Learn: AdminSDHolder, protected groups and SDProp](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-c--protected-accounts-and-groups-in-active-directory)

<!--- Results --->
%TestResult%
