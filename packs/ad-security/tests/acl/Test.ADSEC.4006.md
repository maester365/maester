The owner of a directory object can always change its permissions, whatever they say. If a privileged group, a privileged account or a domain controller is owned by an ordinary account (often the person or tool that created it), that account can grant itself full control and take over the object. Domain controller accounts are commonly owned by the administrator who joined the server before promoting it.

This check lists Tier 0 objects (privileged groups and their members, domain controllers, the built-in Administrator and krbtgt) whose owner is not Tier 0.

#### Remediation action

Make Domain Admins the owner of each object listed (Security tab, Advanced, Owner, Change), or:

```powershell
$path = "AD:\<distinguished name>"
$acl = Get-Acl -Path $path; $acl.SetOwner([System.Security.Principal.NTAccount]'<DOMAIN>\Domain Admins'); Set-Acl -Path $path -AclObject $acl
```

For domain controllers, check afterwards that the previous owner has no other explicit permissions on the object.

#### Related links

- [Microsoft Learn: Securing domain controllers against attack](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/securing-domain-controllers-against-attack)
- [MITRE ATT&CK: File and Directory Permissions Modification: Windows Permissions (T1222.001)](https://attack.mitre.org/techniques/T1222/001/)
- [ANSSI Active Directory checklist: incorrect object owners (vuln_owner)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_owner)

<!--- Results --->
%TestResult%
