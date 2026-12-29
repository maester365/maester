In Active Directory, `userPassword` is by default an ordinary attribute, not the account's real password. `unixUserPassword` and `msSFU30Password` were used by Services for UNIX and Identity Management for UNIX. Values put there, often by migration tools, scripts or people, may be the account's real password in clear text or as a weak hash. Such attributes can be read by many more people than the actual password.

This check lists accounts with a value in any of these attributes. It reports only which attributes are set: their values are never shown. The read can miss values that the connecting account is not allowed to see, so run it with an account that can read every user.

#### Remediation action

1. Find out who or what wrote the value, and whether it matches the account's password.
2. Clear the attributes:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -Clear userPassword, unixUserPassword, msSFU30Password
   ```
3. Reset the password of any account whose password was stored this way.
4. Repeat the search regularly: ASD, CISA and NSA recommend scanning the directory for clear-text credentials every month.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [Microsoft Learn: User-Password attribute](https://learn.microsoft.com/windows/win32/adschema/a-userpassword)
- [MITRE ATT&CK: Unsecured Credentials (T1552)](https://attack.mitre.org/techniques/T1552/)
- [ASD Information Security Manual (ISM-1838, ISM-1839, ISM-1875)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
