Accounts that must sign in with a smart card still have a hidden random password, and its NTLM hash can be used for NTLM sign-in and pass-the-hash. From the Windows Server 2016 domain functional level, Active Directory can change that password automatically according to the password policy, when `msDS-ExpirePasswordsOnSmartCardOnlyAccounts` is TRUE on the domain. Without it, a hash stolen once keeps working indefinitely.

This check runs only when enabled smart-card-only accounts exist. `ADSEC.1013` lists those whose hidden password is old.

#### Remediation action

1. Raise the domain functional level to Windows Server 2016 or later if needed (see `ADSEC.7001`).
2. Turn on rotation:
   ```powershell
   Set-ADObject -Identity (Get-ADDomain).DistinguishedName -Replace @{ 'msDS-ExpirePasswordsOnSmartCardOnlyAccounts' = $true }
   ```

#### Related links

- [Microsoft Learn: What's new in Active Directory Domain Services](https://learn.microsoft.com/windows-server/identity/whats-new-active-directory-domain-services)
- [ANSSI Active Directory checklist: smart card users without password expiry (vuln_smartcard_expire_passwords)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_smartcard_expire_passwords)

<!--- Results --->
%TestResult%
