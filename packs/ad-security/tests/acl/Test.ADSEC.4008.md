`msDS-KeyCredentialLink` holds public keys that can be used to sign in to the account with Kerberos (PKINIT), without its password. Windows Hello for Business uses it legitimately. An attacker who can write this attribute adds a key of their own ("shadow credentials") and can then sign in as the account whenever they like, even after its password is reset.

This check lists enabled Tier 0 user accounts with at least one key credential. Computer accounts, including domain controllers, are left out: they register keys of their own.

#### Remediation action

1. For each account, confirm with its owner whether the keys come from Windows Hello for Business devices they use. Administrators should normally not use Windows Hello for Business with their privileged account.
2. Remove keys that cannot be explained (for example with `Get-ADUser -Properties msDS-KeyCredentialLink` and `Set-ADUser -Clear msDS-KeyCredentialLink`), then reset the password and investigate who wrote them.
3. Check who can write the attribute on privileged accounts with `ADSEC.4007`.
4. Add accounts with known, legitimate keys to `ADSEC.Exclusions` for `ADSEC.4008`.

#### Related links

- [Microsoft Learn: ms-DS-Key-Credential-Link attribute](https://learn.microsoft.com/windows/win32/adschema/a-msds-keycredentiallink)
- [MITRE ATT&CK: Modify Authentication Process (T1556)](https://attack.mitre.org/techniques/T1556/)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)

<!--- Results --->
%TestResult%
