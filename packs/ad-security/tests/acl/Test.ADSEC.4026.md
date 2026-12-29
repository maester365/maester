SYSVOL, which holds every GPO's files and the logon scripts, is replicated between domain controllers by DFS Replication. Its settings live in the directory: the **Domain System Volume** replication group under `CN=DFSR-GlobalSettings,CN=System` (its members, topology and content set), and below each domain controller's computer object a **SYSVOL Subscription** that names the local folder to replicate (`msDFSR-RootPath`) and whether it is enabled or read-only. Whoever can change these objects can point a domain controller's SYSVOL at another folder, add a member that replicates content of their choice, or stop replication, and so change the Group Policy and scripts that domain controllers serve to every computer.

This check reads the permissions of every object of the Domain System Volume replication group and of each domain controller's SYSVOL settings, and lists principals outside Tier 0 that own them or can change them: full control, changing permissions or owner, writing all properties or the replication paths, members and connections, or creating members, subscriptions or connections. ANSSI rates dangerous permissions on these objects at its highest level. If SYSVOL is still replicated by FRS, the check does not apply. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove each unexpected permission. ANSSI recommends restoring the schema defaults: `dsacls "<distinguished name>" /S /T`.
2. Check that each domain controller's `msDFSR-RootPath` still points to its own SYSVOL folder (`C:\Windows\SYSVOL\domain` by default) and that the replication group lists only domain controllers.

#### Related links

- [ANSSI Active Directory checklist: dangerous permissions on SYSVOL DFSR settings objects (vuln_permissions_dfsr_sysvol)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_dfsr_sysvol)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)
- [MITRE ATT&CK: File and Directory Permissions Modification: Windows File and Directory Permissions Modification (T1222.001)](https://attack.mitre.org/techniques/T1222/001/)

<!--- Results --->
%TestResult%
