Some user rights are as good as administrator rights on the computers they apply to. *Debug programs* lets a process read and change the memory of any other process, including LSASS. *Back up* and *Restore files and directories* let it read or replace any file, including the directory database on a domain controller. *Load and unload device drivers* runs code in the kernel. *Act as part of the operating system*, *Create a token object*, *Impersonate a client* and *Replace a process level token* lead to SYSTEM. *Take ownership* and *Modify an object label* get past any permission. *Manage auditing and security log* lets the holder clear the security log. *Enable computer and user accounts to be trusted for delegation* and *Synchronize directory service data*, granted on domain controllers, give control of the domain. Granted by a GPO linked to the domain or the Domain Controllers OU, any of them makes the holder a domain administrator in all but name.

This check reads the security template (`GptTmpl.inf`) of every Group Policy object in SYSVOL and lists principals outside Tier 0 that are granted one of these rights. LOCAL SERVICE, NETWORK SERVICE, SERVICE and IIS_IUSRS are not listed, because Windows grants some of these rights to them by default. Per-service SIDs (`NT SERVICE\...`, IIS application pools and the like, `S-1-5-80-...`) are listed only in GPOs linked to the domain or the Domain Controllers OU, which apply to domain controllers: the CIS benchmark for domain controllers allows *Replace a process level token* only for LOCAL SERVICE and NETWORK SERVICE, and Microsoft recommends against installing applications such as SQL Server on domain controllers. On member servers they are allowed, as CIS allows them for SQL Server and IIS. A grant written as a name instead of a SID is listed as it is written. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time. If a GPO's files cannot be read and nothing is found in the others, the result is Investigate, never a pass.

Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to hold these rights and are not listed, with one exception. *Act as part of the operating system*, *Create a token object*, *Access Credential Manager as a trusted caller*, *Modify an object label* and *Synchronize directory service data* are listed whoever holds them, Administrators included, because the CIS benchmark says no one should be granted them; SYSTEM has them anyway.

#### Remediation action

1. Open each GPO listed in the Group Policy Management Console and go to **Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > User Rights Assignment**.
2. Remove the principal from the right, or leave the right **Not Defined** to keep Windows' default.
3. If a service account needs the right (a backup agent, for example), grant it only on the servers that run the service, through a GPO linked to those servers alone, and treat those servers and the account as Tier 0.
4. A per-service SID listed for a domain controller usually means an application, such as SQL Server, is installed on it: move the application to a member server.

#### Related links

- [Microsoft Learn: User Rights Assignment](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/user-rights-assignment)
- [Microsoft Learn: Security considerations for a SQL Server installation](https://learn.microsoft.com/sql/sql-server/install/security-considerations-for-a-sql-server-installation)
- [CIS Microsoft Windows Server 2025 Benchmark (2.2)](https://www.cisecurity.org/benchmark/microsoft_windows_server)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)
- [MITRE ATT&CK: Access Token Manipulation (T1134)](https://attack.mitre.org/techniques/T1134/)

<!--- Results --->
%TestResult%
