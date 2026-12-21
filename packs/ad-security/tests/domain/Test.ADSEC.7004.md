Domain controllers offer the Name Service Provider Interface (NSPI), an RPC interface that Outlook and other address book clients use. By default it needs authentication. When the eighth character of `dSHeuristics` is set, anonymous clients can use it too, and list users, groups and their attributes without an account.

The forest-wide `dSHeuristics` value is stored on `CN=Directory Service,CN=Windows NT,CN=Services` in the configuration partition. Each character position controls one behaviour (MS-ADTS 6.1.1.2.4.1.2).

#### Remediation action

Set the eighth character back to 0 (keep the other characters as they are), after checking that no old client relies on anonymous address book access.

#### Related links

- [Microsoft Learn: DS-Heuristics attribute](https://learn.microsoft.com/windows/win32/adschema/a-dsheuristics)
- [ANSSI Active Directory checklist: dangerous dSHeuristics settings (vuln_dsheuristics_bad)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dsheuristics_bad)

<!--- Results --->
%TestResult%
