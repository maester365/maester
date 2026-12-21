The functional level decides which Active Directory features domain controllers can use. Several security features need a recent level: Protected Users protections enforced by domain controllers and authentication policies (Windows Server 2012 R2), automatic rotation of smart-card-only account passwords and Privileged Access Management time-limited group membership (Windows Server 2016). An old level also usually means old domain controllers once existed, and possibly still do.

This check passes when both the domain and the forest are at Windows Server 2016 or later.

#### Remediation action

1. Make sure every domain controller runs Windows Server 2016 or later, and retire older ones.
2. Raise the domain functional level, then the forest functional level (this cannot be undone):
   ```powershell
   Set-ADDomainMode -Identity <domain> -DomainMode Windows2016Domain
   Set-ADForestMode -Identity <forest> -ForestMode Windows2016Forest
   ```

#### Related links

- [Microsoft Learn: Active Directory Domain Services functional levels](https://learn.microsoft.com/windows-server/identity/ad-ds/active-directory-functional-levels)
- [ANSSI Active Directory checklist: insufficient forest and domain functional levels (vuln_functional_level)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_functional_level)

<!--- Results --->
%TestResult%
