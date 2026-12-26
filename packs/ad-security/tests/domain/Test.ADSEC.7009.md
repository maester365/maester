A working domain controller updates its own `lastLogonTimestamp` regularly. One that has not done so for 45 days is usually offline, or was removed without cleaning up its metadata. A domain controller that comes back after longer than the tombstone lifetime can reintroduce deleted objects, and leftover objects of a removed DC keep a trusted computer account and its rights in the directory.

This check lists domain controller accounts whose `lastLogonTimestamp` is older than 45 days or not set. The 45 days follow ANSSI, which rates an inactive domain controller among its most severe findings (grade 1).

#### Remediation action

1. Find out whether each listed domain controller still exists.
2. For a domain controller that is gone, clean up its metadata:
   ```powershell
   Remove-ADDomainController -Identity <dc name> -ForceRemoval   # on the DC itself if it still runs, else use ntdsutil metadata cleanup or Active Directory Sites and Services
   ```
3. For one that is offline, bring it back before the tombstone lifetime ends, or demote and rebuild it.

#### Related links

- [Microsoft Learn: Clean up Active Directory domain controller server metadata](https://learn.microsoft.com/windows-server/identity/ad-ds/deploy/ad-ds-metadata-cleanup)
- [ANSSI Active Directory checklist: inactive domain controllers (vuln_password_change_inactive_dc)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_password_change_inactive_dc)

<!--- Results --->
%TestResult%
