The tombstone lifetime sets how long deleted objects are kept (as tombstones) before they are purged. It also sets the useful life of a backup: a domain controller restored from a backup older than the tombstone lifetime can bring deleted objects back. A short lifetime therefore shortens how far back you can recover, and how long a domain controller can be offline before it must be rebuilt.

This check reads `tombstoneLifetime` on `CN=Directory Service,CN=Windows NT,CN=Services` in the configuration partition. When it is not set, domain controllers use 60 days, the value in forests first created on Windows 2000 or Windows Server 2003. Forests created later get 180 days, the value this check expects. With the Recycle Bin enabled (`ADSEC.7027`), deleted objects first stay whole and restorable for the deleted object lifetime (`msDS-deletedObjectLifetime` on the same object, the tombstone lifetime when not set), and only then become tombstones; the check expects that period to be 180 days or more too, so that objects deleted by mistake or by an attacker can still be restored whole when the deletion is noticed.

#### Remediation action

1. Set the tombstone lifetime to 180 days or more:
   ```powershell
   Set-ADObject -Identity "CN=Directory Service,CN=Windows NT,CN=Services,$((Get-ADRootDSE).configurationNamingContext)" -Replace @{ tombstoneLifetime = 180 }
   # With the Recycle Bin enabled, if the deleted object lifetime is set below 180 days:
   Set-ADObject -Identity "CN=Directory Service,CN=Windows NT,CN=Services,$((Get-ADRootDSE).configurationNamingContext)" -Replace @{ 'msDS-deletedObjectLifetime' = 180 }
   ```
2. Keep domain controller backups younger than the tombstone lifetime (`ADSEC.7021`).

#### Related links

- [Microsoft Learn: Tombstone-Lifetime attribute](https://learn.microsoft.com/windows/win32/adschema/a-tombstonelifetime)
- [Microsoft Learn: ms-DS-Deleted-Object-Lifetime attribute](https://learn.microsoft.com/windows/win32/adschema/a-msds-deletedobjectlifetime)
- [Microsoft Learn: Active Directory forest recovery guide](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/forest-recovery-guide/ad-forest-recovery-guide)

<!--- Results --->
%TestResult%
