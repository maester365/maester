The built-in operator groups have far more power than their names suggest. Members of Account Operators can manage most accounts and groups; Server Operators and Backup Operators can sign in to domain controllers, back up the domain database and change system files; Print Operators can load drivers on domain controllers. Each is a known path to full control of the domain, and Microsoft recommends keeping them empty.

This check lists direct and nested members of Account Operators, Server Operators, Print Operators and Backup Operators. Other checks protect these members as Tier 0, but still report the permissions they hold, since membership of an operator group is not a reason to trust them.

#### Remediation action

1. For each member, find which tasks it needs, and grant those through delegated permissions on the right OUs or with a dedicated group, instead of an operator group.
2. Remove the members:
   ```powershell
   Remove-ADGroupMember -Identity 'Account Operators' -Members <sAMAccountName>
   ```
3. Backup software that needs Backup Operators should use a dedicated account treated as Tier 0.

#### Related links

- [Microsoft Learn: Active Directory security groups](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups)

<!--- Results --->
%TestResult%
