Without the Recycle Bin, a deleted object becomes a tombstone that keeps only a few attributes: group memberships, most properties and links are lost, so restoring a deleted user, group or OU means an authoritative restore from backup. With it enabled, deleted objects keep all their attributes for the deleted object lifetime and can be restored whole, which matters both for mistakes and for recovering from an attacker deleting objects.

This check reads `msDS-EnabledFeature` on the forest's Partitions container. The Recycle Bin needs the Windows Server 2008 R2 forest functional level, and cannot be turned off once enabled.

#### Remediation action

Enable it once, as an Enterprise Admin:

```powershell
Enable-ADOptionalFeature -Identity 'Recycle Bin Feature' -Scope ForestOrConfigurationSet -Target (Get-ADForest).Name
```

Objects deleted before it was enabled cannot be restored with it.

#### Related links

- [Microsoft Learn: Active Directory Recycle Bin](https://learn.microsoft.com/windows-server/identity/ad-ds/get-started/adac/active-directory-recycle-bin)
- [MITRE ATT&CK: Data Destruction (T1485)](https://attack.mitre.org/techniques/T1485/)

<!--- Results --->
%TestResult%
