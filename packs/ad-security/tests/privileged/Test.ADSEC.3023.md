Read-only domain controllers (RODCs) are meant for places that cannot be physically secured, so the domain limits what they hold. Two domain groups set defaults for every RODC: Allowed RODC Password Replication Group (empty by default) lists accounts whose passwords every RODC may cache, and Denied RODC Password Replication Group holds the administrative groups and accounts whose passwords must never be cached. Each RODC also has its own `krbtgt_<number>` account, which signs the tickets it issues, and receives SYSVOL as a read-only replica.

This check reports:

- members of Allowed RODC Password Replication Group (ANSSI: the group should be empty, with per-site groups added to each RODC instead);
- default members missing from Denied RODC Password Replication Group: Domain Controllers, Read-only Domain Controllers, Group Policy Creator Owners, Domain Admins, Cert Publishers, krbtgt, and in the forest root domain Enterprise Admins and Schema Admins (the list ANSSI checks);
- `krbtgt_<number>` accounts no longer linked to an RODC, left behind when an RODC was removed without cleanup;
- RODCs whose SYSVOL DFS Replication subscription is not marked read-only.

Each RODC's own Allowed and Denied lists are checked by `ADSEC.3017`, and cached Tier 0 passwords by `ADSEC.3016`.

#### Remediation action

1. Empty Allowed RODC Password Replication Group; add a group of each site's users and computers to that site's RODC instead.
2. Add the missing default members back to Denied RODC Password Replication Group.
3. Delete orphaned `krbtgt_<number>` accounts after confirming no RODC uses them (`msDS-KrbTgtLink` on each RODC).
4. Set `msDFSR-ReadOnly` back to `TRUE` on the RODC's SYSVOL subscription, or demote and promote the RODC again.

#### Related links

- [Microsoft Learn: Active Directory security groups (Allowed RODC Password Replication Group)](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups#allowed-rodc-password-replication)
- [Microsoft Learn: Active Directory security groups (Denied RODC Password Replication Group)](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups#denied-rodc-password-replication)
- [Microsoft Learn: ms-DS-KrbTgt-Link-BL attribute](https://learn.microsoft.com/windows/win32/adschema/a-msds-krbtgtlinkbl)
- [Microsoft Learn: ms-DFSR-ReadOnly attribute](https://learn.microsoft.com/windows/win32/adschema/a-msdfsr-readonly)
- [ANSSI Active Directory checklist: replication groups for RODCs (allow) (vuln_rodc_allowed_group)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_rodc_allowed_group)
- [ANSSI Active Directory checklist: replication groups for RODCs (denied) (vuln_rodc_denied_group)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_rodc_denied_group)
- [ANSSI Active Directory checklist: orphan RODC krbtgt accounts (vuln_rodc_orphan_krbtgt)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_rodc_orphan_krbtgt)
- [MITRE ATT&CK: OS Credential Dumping (T1003)](https://attack.mitre.org/techniques/T1003/)

<!--- Results --->
%TestResult%
