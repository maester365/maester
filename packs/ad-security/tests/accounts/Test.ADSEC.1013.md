When "Smart card is required for interactive logon" is set, Active Directory gives the account a random password that nobody knows. The account's NTLM hash still works for NTLM sign-in and pass-the-hash, though. Unless that hidden password is changed, a hash stolen once keeps working, even after the smart card is revoked.

This check lists enabled smart-card-only accounts (`SMARTCARD_REQUIRED`) whose password is older than the `ADSEC.StalePasswordDays` setting (1095 days, 3 years, by default; the same setting as `ADSEC.1006`).

#### Remediation action

1. Turn on automatic rotation for the domain (functional level Windows Server 2016 or later): `ADSEC.7008` checks this setting.
2. For an immediate fix, clear and set "Smart card is required for interactive logon" again, which creates a new random password:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -SmartcardLogonRequired $false
   Set-ADUser -Identity <sAMAccountName> -SmartcardLogonRequired $true
   ```

#### Related links

- [Microsoft Learn: What's new in Active Directory Domain Services (rolling NTLM secrets)](https://learn.microsoft.com/windows-server/identity/whats-new-active-directory-domain-services)
- [MITRE ATT&CK: Use Alternate Authentication Material: Pass the Hash (T1550.002)](https://attack.mitre.org/techniques/T1550/002/)
- [ANSSI Active Directory checklist: smart card users without password expiry (vuln_smartcard_expire_passwords)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_smartcard_expire_passwords)

<!--- Results --->
%TestResult%
