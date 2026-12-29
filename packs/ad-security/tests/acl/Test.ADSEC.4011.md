LAPS (the legacy Microsoft LAPS and Windows LAPS without encryption) stores each computer's local administrator password in clear text, in a confidential attribute (`ms-Mcs-AdmPwd` or `msLAPS-Password`). Only principals with control access on the attribute can read it, but that right is also part of "All extended rights" and full control, which are often granted broadly on OUs or computer objects without that effect in mind. A principal that can read the password of a computer is an administrator of it.

This check reads the permissions of every computer with a LAPS password and lists principals outside Tier 0 that can read it, with how many computers they can read. The owner of a computer object counts as a reader, because an owner can change the object's permissions and grant itself access; computers joined to the domain by ordinary users (for example through the machine account quota, `ADSEC.7002`) are owned by those users. Help desk or workstation administrator groups are usually intended readers: exclude them with `ADSEC.Exclusions` for `ADSEC.4011`. Encrypted Windows LAPS passwords are protected by their own list of authorised decryptors and are not covered. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted. The check is rated High: a LAPS password gives administrator access to its computer over the network straight away, and a single broad grant on an OU exposes the password of every computer below it.

#### Remediation action

1. Remove "All extended rights" and full control from principals that do not need them, on the OUs and computer objects concerned.
2. Grant password read access explicitly to the intended groups only (`Set-LapsADReadPasswordPermission` or `Set-AdmPwdReadPasswordPermission`).
3. Make Domain Admins the owner of computers owned by ordinary users, and join computers with a dedicated, delegated account rather than personal accounts.
4. Move to Windows LAPS with password encryption, so that only authorised decryptors can read passwords.

#### Related links

- [Microsoft Learn: Windows LAPS overview](https://learn.microsoft.com/windows-server/identity/laps/laps-overview)
- [Microsoft Learn: Set-LapsADReadPasswordPermission](https://learn.microsoft.com/powershell/module/laps/set-lapsadreadpasswordpermission)

<!--- Results --->
%TestResult%
