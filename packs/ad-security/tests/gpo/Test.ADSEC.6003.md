The owner of a Group Policy object can always change its permissions, and so can give itself the right to edit it. A GPO created by a member of Group Policy Creator Owners, or by an administrator's day-to-day account, is owned by that account. If the GPO is later linked where it applies to servers or domain controllers, its owner gains control of them.

This check lists GPOs whose directory object is owned by a principal outside Tier 0, and marks those linked to the domain or the Domain Controllers OU. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

Make Domain Admins the owner of each GPO listed, especially those linked to the domain or the Domain Controllers OU:

```powershell
$path = "AD:\CN=<GUID>,CN=Policies,CN=System,<domain DN>"
$acl = Get-Acl -Path $path; $acl.SetOwner([System.Security.Principal.NTAccount]'<DOMAIN>\Domain Admins'); Set-Acl -Path $path -AclObject $acl
```

Also change the owner of the GPO's folder in SYSVOL to match.

#### Related links

- [Microsoft Learn: Group Policy Creator Owners](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)
- [ANSSI Active Directory checklist: incorrect object owners (vuln_owner)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_owner)

<!--- Results --->
%TestResult%
