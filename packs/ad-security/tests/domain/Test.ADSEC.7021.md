A domain controller backup is the only way back from a forest-wide disaster, such as ransomware that encrypts every domain controller, a destructive attack or a corrupting change that replicates everywhere. Microsoft's forest recovery process starts from a backup of a domain controller in each domain. Without a recent backup, recovery means rebuilding the forest.

A backup made through the directory's backup interface (Windows Server Backup, or any backup product that uses the Active Directory VSS writer) records its time in the `dSASignature` attribute of each naming context. This check reads that attribute's replication metadata on the domain, configuration and schema naming contexts, and on the DNS application partitions when they exist. It lists contexts that have never been backed up, or not within `ADSEC.BackupDays` (7 days by default). A snapshot of a virtual machine that bypasses the writer does not count, and is not a supported way to back up a domain controller.

#### Remediation action

1. Back up the system state of at least one domain controller in each domain daily, with a product that uses the Active Directory VSS writer, for example:
   ```powershell
   wbadmin start systemstatebackup -backupTarget:E: -quiet
   ```
2. Protect backups as well as the domain controllers themselves, because they hold a copy of every password hash: encrypt them, store them immutably, let only backup administrators reach them, and run the backup infrastructure with credentials separate from the domain (ASD, CISA and NSA; ISM-1928, ISM-2151, ISM-2152). Keep them younger than the tombstone lifetime (`ADSEC.7023`).
3. Test a restore in an isolated network as part of disaster recovery exercises, following the forest recovery guide (ISM-1515).

#### Related links

- [Microsoft Learn: Active Directory forest recovery guide](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/forest-recovery-guide/ad-forest-recovery-guide)
- [Microsoft Learn: Backing up a full server](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/forest-recovery-guide/ad-forest-recovery-backing-up-a-full-server)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1511, ISM-1928, ISM-2151, ISM-2152, ISM-1515)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [MITRE ATT&CK: Inhibit System Recovery (T1490)](https://attack.mitre.org/techniques/T1490/)

<!--- Results --->
%TestResult%
