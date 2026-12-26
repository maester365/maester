The File Replication Service (FRS) is deprecated and no longer receives fixes; domain controllers running Windows Server 2019 or later cannot be added to a domain that still uses it for SYSVOL. FRS is also less reliable, which can leave Group Policy and logon scripts different on each domain controller, including security settings.

This check reads the SYSVOL migration state (`msDFSR-Flags` on `CN=DFSR-GlobalSettings,CN=System`) and whether DFS Replication is configured for SYSVOL. It passes when the migration has reached the Eliminated state, or when SYSVOL was set up with DFS Replication from the start.

#### Remediation action

Migrate SYSVOL replication to DFS Replication with `dfsrmig`, moving through the Prepared, Redirected and Eliminated states and checking replication at each step:

```powershell
dfsrmig /setglobalstate 1   # then 2, then 3
dfsrmig /getmigrationstate
```

#### Related links

- [Microsoft Learn: Migrate SYSVOL replication to DFS Replication](https://learn.microsoft.com/windows-server/storage/dfs-replication/migrate-sysvol-to-dfsr)
- [ANSSI Active Directory checklist: SYSVOL replication through NTFRS (vuln_sysvol_ntfrs)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_sysvol_ntfrs)

<!--- Results --->
%TestResult%
