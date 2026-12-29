Since Windows Server 2003, domain controllers allow anonymous LDAP clients only to bind and read the root of the directory. Setting the seventh character of `dSHeuristics` to 2 removes that restriction: anonymous users can then search and read whatever the permissions allow, which is often a lot (for example through Pre-Windows 2000 Compatible Access, see `ADSEC.3013`). That lets anyone on the network list users, groups and computers without an account.

The forest-wide `dSHeuristics` value is stored on `CN=Directory Service,CN=Windows NT,CN=Services` in the configuration partition. Each character position controls one behaviour (MS-ADTS 6.1.1.2.4.1.2).

#### Remediation action

1. Find out which application needed anonymous access, and give it a service account instead.
2. Set the seventh character back to 0 (keep the other characters as they are), for example with ADSI Edit or:
   ```powershell
   $ds = "CN=Directory Service,CN=Windows NT,CN=Services,$((Get-ADRootDSE).configurationNamingContext)"
   Set-ADObject -Identity $ds -Replace @{ dSHeuristics = '<value with character 7 set to 0>' }
   ```

#### Related links

- [Microsoft Learn: DS-Heuristics attribute](https://learn.microsoft.com/windows/win32/adschema/a-dsheuristics)
- [ANSSI Active Directory checklist: dangerous dSHeuristics settings (vuln_dsheuristics_bad)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dsheuristics_bad)

<!--- Results --->
%TestResult%
