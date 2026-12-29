Since Windows Server 2012 R2 (with the 2016 changes back-ported), domain controllers refuse to create a user principal name (UPN) or service principal name (SPN) that another object in the forest already has. Duplicates confuse Kerberos: a ticket may be issued for the wrong account, which can break services or let an attacker who sets a duplicate SPN receive tickets meant for another service. The 21st character of `dSHeuristics` turns these checks off.

The forest-wide `dSHeuristics` value is stored on `CN=Directory Service,CN=Windows NT,CN=Services` in the configuration partition. Each character position controls one behaviour (MS-ADTS 6.1.1.2.4.1.2).

#### Remediation action

1. Set the 21st character back to 0 (keep the other characters, including the markers in positions 10 and 20).
2. Look for duplicates that were created while the checks were off, for example with `setspn -X -F` for SPNs.

#### Related links

- [Microsoft Learn: DS-Heuristics attribute](https://learn.microsoft.com/windows/win32/adschema/a-dsheuristics)
- [ANSSI Active Directory checklist: dangerous dSHeuristics settings (vuln_dsheuristics_bad)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dsheuristics_bad)

<!--- Results --->
%TestResult%
