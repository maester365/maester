Every 60 minutes, the SDProp process copies the permissions of `CN=AdminSDHolder,CN=System` onto every member of the protected groups (Domain Admins, Enterprise Admins, Administrators and others) and onto the groups themselves. Anyone who can change AdminSDHolder therefore controls every privileged account within the hour, and any change made directly on a privileged account is overwritten. Adding a permission to AdminSDHolder is a well-known way to keep control of a domain.

This check lists principals outside Tier 0 that can take control of AdminSDHolder: full control, changing its permissions or owner, writing its properties, its extended rights, or owning it. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove each unexpected entry from the AdminSDHolder permissions (Active Directory Users and Computers with Advanced Features, `CN=AdminSDHolder,CN=System`, Security tab), or with `dsacls`:
   ```powershell
   dsacls "CN=AdminSDHolder,CN=System,<domain DN>" /R "<DOMAIN>\<principal>"
   ```
2. Treat an unexplained entry as a sign of compromise: find who added it and when, and review what the principal did.
3. Within an hour, SDProp puts the corrected permissions back on every protected object.

#### Related links

- [Microsoft Learn: Appendix C - Protected accounts and groups in Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-c--protected-accounts-and-groups-in-active-directory)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)
- [ANSSI Active Directory checklist: dangerous permissions on AdminSDHolder (vuln_permissions_adminsdholder)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_adminsdholder)

<!--- Results --->
%TestResult%
