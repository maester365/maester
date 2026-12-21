Key Admins and Enterprise Key Admins (Windows Server 2016 and later) exist to manage Windows Hello for Business keys: they need write access to `msDS-KeyCredentialLink` only. Some early Windows Server 2016 deployments, through a known issue in domain preparation, granted Enterprise Key Admins full control of the domain object instead. Members can then take over the domain, which few organisations realise, since these groups look harmless.

This check reports full control for either group on the domain object.

#### Remediation action

Replace the full control entry with the intended one: Read and write `msDS-KeyCredentialLink`, applied to this object and all descendant objects. For example, remove the entry in the domain object's advanced security settings, then add:

```powershell
dsacls "<domain DN>" /G "<DOMAIN>\Enterprise Key Admins:RPWP;msDS-KeyCredentialLink" /I:T
```

#### Related links

- [Microsoft Learn: Windows Hello for Business](https://learn.microsoft.com/windows/security/identity-protection/hello-for-business/)
- [Microsoft Learn: Active Directory security groups](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups)

<!--- Results --->
%TestResult%
