The SDProp process keeps the permissions of protected groups and their members in line with the AdminSDHolder object, undoing changes made directly to them. The 16th character of `dSHeuristics` (`dwAdminSDExMask`) can take Account Operators (1), Server Operators (2), Print Operators (4) and Backup Operators (8) out of that protection. Their members then keep the permissions inherited from their OU, so delegated users may be able to take them over, while the groups keep their powerful rights on domain controllers.

The forest-wide `dSHeuristics` value is stored on `CN=Directory Service,CN=Windows NT,CN=Services` in the configuration partition. Each character position controls one behaviour (MS-ADTS 6.1.1.2.4.1.2).

#### Remediation action

1. Better still, empty the operator groups (see `ADSEC.3007`).
2. Set the 16th character back to 0 (keep the other characters as they are).

#### Related links

- [Microsoft Learn: Appendix C - Protected accounts and groups in Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-c--protected-accounts-and-groups-in-active-directory)
- [ANSSI Active Directory checklist: dangerous dSHeuristics settings (vuln_dsheuristics_bad)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dsheuristics_bad)

<!--- Results --->
%TestResult%
