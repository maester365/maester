Pre-Windows 2000 Compatible Access grants read access to user and group information through the older remote procedure calls (SAMR and LSA) that Windows NT 4.0 relied on. ANSSI expects it to contain only Authenticated Users, and the ASD ISM (ISM-1846) says it should contain no user accounts. Each extra member widens who can enumerate the domain this way; Everyone and Anonymous Logon, which let anyone in without an account, are reported by `ADSEC.3013`.

This check lists the direct members of the group other than Authenticated Users, Everyone and Anonymous Logon. Installing Active Directory Certificate Services adds the CA's computer account; ANSSI notes it can usually be removed, and the change is easy to undo.

#### Remediation action

Remove the extra members after checking that nothing depends on them (old NT 4.0 era applications or appliances):

```powershell
Remove-ADGroupMember -Identity 'S-1-5-32-554' -Members <member>
```

#### Related links

- [Microsoft Learn: Active Directory security groups (Pre-Windows 2000 Compatible Access)](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups#prewindows-2000-compatible-access)
- [ASD Information Security Manual (ISM-1846)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: use of the Pre-Windows 2000 Compatible Access group (vuln_compatible_2000_not_default)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_compatible_2000_not_default)
- [MITRE ATT&CK: Account Discovery: Domain Account (T1087.002)](https://attack.mitre.org/techniques/T1087/002/)

<!--- Results --->
%TestResult%
