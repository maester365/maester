Each read-only domain controller (RODC) has a Password Replication Policy: an Allowed list (`msDS-RevealOnDemandGroup`) of accounts whose passwords it may cache, and a Denied list (`msDS-NeverRevealGroup`) that always wins. By default, the Denied list includes the Denied RODC Password Replication Group, which contains the main administrative groups. Allowing broad groups, or any privileged principal, means that compromising the RODC gives away those passwords.

This check reports, for each RODC, Allowed entries that are Tier 0, broad groups (Domain Users, Domain Computers, Authenticated Users, Everyone) or other built-in principals (relative ID below 1000, apart from Allowed RODC Password Replication Group), and a Denied list missing any of its defaults: Administrators, Server Operators, Account Operators, Backup Operators and Denied RODC Password Replication Group (the lists ANSSI checks). The domain-wide groups are checked by `ADSEC.3023`.

#### Remediation action

1. Limit the Allowed list to the users and computers of the RODC's site, ideally through a group per site.
2. Put the missing defaults back on the Denied list, and keep privileged groups in Denied RODC Password Replication Group:
   ```powershell
   Add-ADDomainControllerPasswordReplicationPolicy -Identity <rodc> -DeniedList 'Administrators', 'Server Operators', 'Account Operators', 'Backup Operators', 'Denied RODC Password Replication Group'
   ```
3. Check which passwords were already cached (`ADSEC.3016`) and reset any that should not have been.

#### Related links

- [Microsoft Learn: Add-ADDomainControllerPasswordReplicationPolicy](https://learn.microsoft.com/powershell/module/activedirectory/add-addomaincontrollerpasswordreplicationpolicy)
- [ANSSI Active Directory checklist: RODC allowed replication group (vuln_rodc_allowed_group)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_rodc_allowed_group)
- [ANSSI Active Directory checklist: RODC denied replication group (vuln_rodc_denied_group)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_rodc_denied_group)
- [ANSSI Active Directory checklist: RODC never-reveal configuration (vuln_rodc_never_reveal)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_rodc_never_reveal)
- [ANSSI Active Directory checklist: privileged accounts in RODC reveal attributes (vuln_rodc_reveal)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_rodc_reveal)
- [MITRE ATT&CK: OS Credential Dumping: NTDS (T1003.003)](https://attack.mitre.org/techniques/T1003/003/)

<!--- Results --->
%TestResult%
