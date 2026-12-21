A roaming profile is copied from a file share to every computer the account signs in to. Anyone who can write to that share, or to the file server, can plant start-up programs, scripts or settings in an administrator's profile and have them run the next time the administrator signs in, possibly on a domain controller. File servers and their administrators are rarely Tier 0.

This check lists enabled Tier 0 user accounts with `profilePath` set.

#### Remediation action

1. Clear the profile path for administrative accounts, which should use local profiles on privileged access workstations:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -Clear profilePath
   ```
2. If a roaming profile is required, keep it on a share that only Tier 0 administrators can change.

#### Related links

- [Microsoft Learn: Privileged access workstations](https://learn.microsoft.com/security/privileged-access-workstations/privileged-access-devices)
- [MITRE ATT&CK: Boot or Logon Autostart Execution (T1547)](https://attack.mitre.org/techniques/T1547/)

<!--- Results --->
%TestResult%
