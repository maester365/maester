Privileged accounts that sign in with a password are exposed to every attack on passwords: phishing, guessing and password spraying, reuse of a password leaked elsewhere, keyloggers on the admin's workstation, and offline cracking of captured hashes and tickets. One password for one Tier 0 account is enough to take control of the domain. A password is a single factor that can be copied and replayed by anyone who learns it; a strong credential, such as a smart card whose private key never leaves the card and needs a PIN, cannot be phished or guessed and proves both something the admin has and something they know.

When "Smart card is required for interactive logon" is set (`SMARTCARD_REQUIRED` in `userAccountControl`), the account can no longer sign in interactively with a password, and Active Directory replaces its password with a long random value that nobody knows. Microsoft recommends the setting for all administrative accounts, and the ASD ISM asks for phishing-resistant multi-factor authentication for privileged users (ISM-1173, ISM-1682). Under NIST SP 800-63B-4 a password alone is a single-factor authenticator; only a phishing-resistant, hardware-backed authenticator such as a smart card reaches the highest assurance level.

Tier 0 accounts are the members, direct or nested, of the groups Active Directory protects (Administrators, Domain Admins, Enterprise Admins, Schema Admins, the operator groups and others), plus any SIDs in the `ADSEC.ExtraTier0Sids` setting.

This check lists enabled Tier 0 user accounts without the setting. The built-in Administrator account (relative ID 500) is the one permitted exception. Microsoft reserves it for building the domain and for disaster recovery, and it is often kept as the break-glass account. Smart card sign-in depends on the certificate authority: the domain controller checks each user's certificate against its revocation list, and needs a valid list to be published and reachable. During a forest recovery the certificate authority, and the places it publishes those lists, may not be restored yet, or the lists may have expired. If the built-in Administrator also required a smart card, that would leave the recovery without an account that signs in with a password. Protect it in other ways: a long password kept offline, used only for recovery, and monitored when it signs in; `ADSEC.1014` and `ADSEC.1015` cover its password age and use. `krbtgt`, computers and managed service accounts are left out: they do not sign in interactively, and their passwords are long, random and changed automatically.

#### Remediation action

1. Issue each administrator a smart card (or a virtual smart card) with a sign-in certificate, then set the flag on their admin account:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -SmartcardLogonRequired $true
   ```
2. Service accounts cannot use a smart card. Take them out of the privileged groups and grant only the rights the service needs, or move the service to a group managed service account (gMSA); see `ADSEC.3025`.
3. Keep the hidden random password rotating, because its NTLM hash still works for pass-the-hash: set `msDS-ExpirePasswordsOnSmartCardOnlyAccounts` on the domain (`ADSEC.7008`), or clear and set the flag again on a schedule (`ADSEC.1013`).
4. Anyone who can reset the account's password can still set a known one: keep the rights to reset Tier 0 passwords limited to Tier 0.

#### Related links

- [Microsoft Learn: Implementing least-privilege administrative models](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/implementing-least-privilege-administrative-models)
- [Microsoft Learn: Appendix D: Securing built-in Administrator accounts in Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-d--securing-built-in-administrator-accounts-in-active-directory)
- [Microsoft Learn: Certificate requirements and enumeration (smart card sign-in)](https://learn.microsoft.com/windows/security/identity-protection/smart-cards/smart-card-certificate-requirements-and-enumeration)
- [Microsoft Learn: Active Directory forest recovery guide](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/forest-recovery-guide/ad-forest-recovery-guide)
- [NIST SP 800-63B-4: Authentication and authenticator management](https://pages.nist.gov/800-63-4/sp800-63b.html)
- [ASD Information Security Manual (ISM-1173, ISM-1682)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [MITRE ATT&CK: Valid Accounts: Domain Accounts (T1078.002)](https://attack.mitre.org/techniques/T1078/002/)
- [MITRE ATT&CK: Brute Force (T1110)](https://attack.mitre.org/techniques/T1110/)

<!--- Results --->
%TestResult%
