Members of Schema Admins can change the forest schema, which every domain controller in the forest uses. A schema change cannot be undone, and can grant hidden rights on every object of a class (for example, through a changed default security descriptor). The group is only needed while a schema update is being made.

This check lists direct and nested members. The forest root's built-in Administrator is a member by default; Microsoft recommends removing it too.

#### Remediation action

1. Remove all members:
   ```powershell
   Get-ADGroupMember 'Schema Admins' | ForEach-Object { Remove-ADGroupMember -Identity 'Schema Admins' -Members $_ -Confirm:$false }
   ```
2. Add an account only for a planned schema change, and remove it straight afterwards.

#### Related links

- [Microsoft Learn: Appendix E - Securing Enterprise Admins groups (also covers Schema Admins)](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-e--securing-enterprise-admins-groups-in-active-directory)
- [Microsoft Learn: Active Directory security groups](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups)

<!--- Results --->
%TestResult%
