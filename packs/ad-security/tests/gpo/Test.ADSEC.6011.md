Every computer in the domain reads SYSVOL, and Group Policy runs scripts and installs software from it. A new or changed program or script there is either a planned change by an administrator or a sign that someone who can write to SYSVOL is using it to run code across the domain. Changes to it are rare enough to review one by one.

This check lists programs and scripts (`.exe`, `.dll`, `.msi`, `.bat`, `.cmd`, `.ps1`, `.vbs`, `.js`, `.hta`, `.lnk` and similar) anywhere in the domain's SYSVOL folder, including the GPO folders and NETLOGON, whose creation or last-write time falls within the change window, newest first, with the GPO each belongs to. The times are those of the domain controller the pack reads from; a file copied in keeps its original write time but gets a new creation time, so both are considered. The `DfsrPrivate` staging folder is skipped. Folders that cannot be read are named, and make the result Investigate when nothing else is found. The window is set with `ADSEC.ChangeWindowDays` (30 days by default). A change found here is not necessarily malicious: confirm each one against your change records, then exclude reviewed files with `ADSEC.Exclusions` (by path relative to the SYSVOL domain folder) or wait for them to leave the window.

#### Remediation action

1. For each file listed, find out who added or changed it and why: the GPO's owner, your change records, and the security log of the domain controllers (with object access auditing on SYSVOL).
2. Remove files nobody can account for, after keeping a copy for investigation, and review who can write to SYSVOL and to the GPOs concerned (`ADSEC.6002`, `ADSEC.6003`).

#### Related links

- [Microsoft Learn: SYSVOL replication and the SYSVOL folder](https://learn.microsoft.com/troubleshoot/windows-server/group-policy/rebuild-sysvol-tree-and-content-in-a-domain)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)
- [MITRE ATT&CK: Boot or Logon Initialization Scripts: Network Logon Script (T1037.003)](https://attack.mitre.org/techniques/T1037/003/)

<!--- Results --->
%TestResult%
