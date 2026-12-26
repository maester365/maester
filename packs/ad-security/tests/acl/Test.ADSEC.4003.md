AdminSDHolder is protected from inheritance by default: its permissions are set only on the object itself. When inheritance is turned on, every permission granted on `CN=System` or on the domain root that applies to child objects also lands on AdminSDHolder, and from there SDProp copies it to every member of the protected groups. Delegations meant for ordinary objects then reach Domain Admins and Enterprise Admins.

#### Remediation action

1. Turn inheritance off on AdminSDHolder, keeping a copy of the inherited entries, then remove the entries that are not needed:
   ```powershell
   $path = "AD:\CN=AdminSDHolder,CN=System,$((Get-ADDomain).DistinguishedName)"
   $acl = Get-Acl -Path $path; $acl.SetAccessRuleProtection($true, $true); Set-Acl -Path $path -AclObject $acl
   ```
2. Review the remaining permissions with `ADSEC.4002`, and find out who turned inheritance on.

#### Related links

- [Microsoft Learn: Appendix C - Protected accounts and groups in Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-c--protected-accounts-and-groups-in-active-directory)
- [ANSSI Active Directory checklist: dangerous permissions on AdminSDHolder (vuln_permissions_adminsdholder)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_adminsdholder)

<!--- Results --->
%TestResult%
