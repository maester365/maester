A group managed service account (gMSA) is used by the hosts allowed to retrieve its password (`msDS-GroupMSAMembership`, shown by PowerShell as `PrincipalsAllowedToRetrieveManagedPassword`). A gMSA that no host may use, or that has not signed in for months, is most likely left over from a service that was moved or retired. Its permissions, group memberships and delegation settings stay in place, and anyone who is later added to the list of hosts can use them.

This check lists enabled gMSAs that nobody may retrieve the password of, and those that have not signed in for longer than `ADSEC.InactiveDays` (45 days by default, the period after which the ASD ISM asks for unused access to be disabled), going by `lastLogonTimestamp`, which can lag by up to 14 days. A gMSA created within that period is not reported for never having signed in. `ADSEC.1016` reports gMSAs whose password has stopped rotating, which is often the same accounts.

#### Remediation action

1. Find the service that used each account (its description, its service principal names, the hosts once allowed to use it).
2. Remove accounts that are no longer needed:
   ```powershell
   Remove-ADServiceAccount -Identity <name>
   ```
3. For accounts still needed, set the hosts that use them:
   ```powershell
   Set-ADServiceAccount -Identity <name> -PrincipalsAllowedToRetrieveManagedPassword <host or group>
   ```

#### Related links

- [Microsoft Learn: Group Managed Service Accounts overview](https://learn.microsoft.com/windows-server/security/group-managed-service-accounts/group-managed-service-accounts-overview)
- [MITRE ATT&CK: Valid Accounts: Domain Accounts (T1078.002)](https://attack.mitre.org/techniques/T1078/002/)
- [ASD Information Security Manual (ISM-1404)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
