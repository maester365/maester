DCShadow is an attack in which someone with Domain Admin or equivalent rights briefly registers an ordinary computer as a domain controller (an NTDS Settings object in the Sites container and replication service names on the computer account), pushes changes to the real domain controllers by replication, and unregisters again. The changes (new SID history, permission changes, group memberships) bypass most logging, because they arrive as replication rather than as LDAP writes. Unsuccessful or interrupted attempts can leave the registration behind.

This check lists NTDS Settings objects whose server is not linked to a domain controller account of this domain, and computers that carry the directory replication (`E3514235-4B06-11D1-AB04-00C04FC2DCD2/...`) or global catalog (`GC/...`) service names without being domain controllers. Leftovers from domain controllers that were not removed cleanly also appear here; they should be cleaned up anyway. As the registration is normally removed within seconds, a pass does not prove DCShadow was never used: look also at `ADSEC.9001`, `ADSEC.9004` and `ADSEC.9007`.

#### Remediation action

1. For leftovers of a removed domain controller, clean up its metadata (Active Directory Sites and Services, delete the server object, or `ntdsutil` metadata cleanup).
2. Otherwise, treat it as an active attack: find who created the objects, isolate the computer, and review recent replicated changes.

#### Related links

- [MITRE ATT&CK: Rogue Domain Controller (T1207)](https://attack.mitre.org/techniques/T1207/)
- [Microsoft Learn: Clean up Active Directory domain controller server metadata](https://learn.microsoft.com/windows-server/identity/ad-ds/deploy/ad-ds-metadata-cleanup)

<!--- Results --->
%TestResult%
