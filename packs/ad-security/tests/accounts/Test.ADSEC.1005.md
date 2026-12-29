"Password never expires" (`DONT_EXPIRE_PASSWORD`, 0x10000 of `userAccountControl`) exempts an account from the domain's maximum password age. Such passwords tend to stay the same for years, so a password that leaked, was guessed or was cracked keeps working. The flag is common on service accounts, which are often privileged and rarely watched.

Current guidance does not ask for regular changes of passwords that are long, unique and checked against breached-password lists: NIST SP 800-63B-4 says verifiers must not require periodic changes, and Microsoft's security baseline no longer sets a maximum password age. ANSSI still flags never-expiring passwords, and expects privileged account passwords to be renewed at least every 3 years. Where your policy follows NIST, a never-expiring password can be acceptable: record the reason with an exclusion.

This check lists enabled user accounts with the flag. Managed service accounts are not included, because their passwords are rotated by Active Directory. `ADSEC.3001` reports privileged accounts with this flag.

#### Remediation action

1. Don't force expiry on every listed account as a matter of course: forced changes lead to weaker, predictable passwords (NIST, Microsoft).
2. Move service accounts to group Managed Service Accounts (gMSA), which rotate their passwords automatically. Where that is not possible, use a managed random password of at least 30 characters (ASD, CISA and NSA guidance).
3. For people's accounts, clear the flag so the password policy applies:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -PasswordNeverExpires $false
   ```
4. Where the flag must stay, add the account to `ADSEC.Exclusions` for `ADSEC.1005` with the reason.

#### Related links

- [NIST SP 800-63B-4: Authentication and authenticator management](https://pages.nist.gov/800-63-4/sp800-63b.html)
- [Microsoft Learn: Maximum password age](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/maximum-password-age)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ANSSI Active Directory checklist: accounts with never-expiring passwords (vuln_dont_expire)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dont_expire)
- [Microsoft Learn: Group Managed Service Accounts overview](https://learn.microsoft.com/windows-server/security/group-managed-service-accounts/group-managed-service-accounts-overview)
- [ASD Information Security Manual (ISM-1685, ISM-1619)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
