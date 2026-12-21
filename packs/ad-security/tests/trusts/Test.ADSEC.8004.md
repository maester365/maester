An outbound trust lets accounts of the trusted domain sign in to this one. With forest-wide (or domain-wide) authentication, the default, every one of those accounts counts as Authenticated Users here and can reach any resource open to that group, read most of the directory, and try attacks such as Kerberoasting. Selective authentication instead lets in only the accounts given the **Allowed to authenticate** permission on specific computers.

This check lists outbound and two-way external and forest trusts without selective authentication (`CROSS_ORGANIZATION`, 0x10 of `trustAttributes`). Trusts within the forest are left out, because they cannot use it. It is a review list: selective authentication suits trusts with other organisations, and takes planning, because each computer the other side uses must be granted access.

#### Remediation action

1. Decide for each trust whether the other domain's users need wide access, for example during a migration.
2. For the others, turn on selective authentication on the trust's **Authentication** tab in Active Directory Domains and Trusts, or with:
   ```powershell
   netdom trust <this domain> /domain:<trusted domain> /SelectiveAuth:Yes
   ```
3. Grant **Allowed to authenticate** on the computer objects the other domain's users need, to a group of those users.
4. Exclude trusts that are meant to stay open with `ADSEC.Exclusions`, recording why.

#### Related links

- [Microsoft Learn: Netdom trust](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/cc835085(v=ws.11))
- [Microsoft Learn: MS-ADTS trustAttributes](https://learn.microsoft.com/openspecs/windows_protocols/ms-adts/e9a2d23c-c31e-4a6f-88a0-6646fdb51a3c)
- [MITRE ATT&CK: Trusted Relationship (T1199)](https://attack.mitre.org/techniques/T1199/)

<!--- Results --->
%TestResult%
