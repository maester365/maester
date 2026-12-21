Every computer joined to the domain is a member of Domain Computers, and by default any user can create up to ten computer accounts (`ADSEC.7002`), choosing their passwords. A permission granted to Domain Computers is therefore available to anyone who controls any domain computer, or who can create one. ASD, CISA and NSA ask, twice, for Domain Computers to have no write or modify permissions on any object in Active Directory.

This check reads the permissions set directly (not inherited) on the domain root, every OU, the default Users, Computers and Managed Service Accounts containers, AdminSDHolder, the Policies container and every Group Policy object, and every Tier 0 object, and lists each where Domain Computers can write: full control, changing permissions or owner, writing properties, validated writes, extended rights (other than Apply Group Policy), creating or deleting objects, or owning the object. "Applies to" shows the object classes an inheritable permission reaches. Other objects (ordinary users and computers, for example) are not read. Domain Computers as a member of a privileged group is reported by `ADSEC.3009`.

#### Remediation action

1. Remove each permission for Domain Computers, or grant it instead to a group that holds only the computers that need it:
   ```powershell
   dsacls "<distinguished name>" /R "<DOMAIN>\Domain Computers"
   ```
2. Set `ms-DS-MachineAccountQuota` to 0 so that users cannot create computer accounts (`ADSEC.7002`).
3. Find out why the permission was granted: an application or a script that ran as a computer account may need it narrowed, not removed.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [MITRE ATT&CK: File and Directory Permissions Modification: Windows File and Directory Permissions Modification (T1222.001)](https://attack.mitre.org/techniques/T1222/001/)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
