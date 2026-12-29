Microsoft Entra seamless single sign-on (SSO) uses a computer account named `AZUREADSSOACC` in each synchronised forest. Its Kerberos key is shared with Microsoft Entra ID, which uses it to decrypt the tickets that domain-joined devices send when users sign in to cloud apps. Anyone who obtains that key can forge such tickets and sign in to Entra ID as any synchronised user who does not need multifactor authentication.

When the account allows RC4 (or has no encryption types set), its tickets are encrypted with RC4, whose key is the account's NT hash: easier to attack and to misuse. Microsoft recommends setting the account to AES256 only.

#### Remediation action

1. Set the account to AES256 only:
   ```powershell
   Set-ADComputer -Identity AZUREADSSOACC -Replace @{ 'msDS-SupportedEncryptionTypes' = 16 }
   ```
2. Roll over the key afterwards (see `ADSEC.9501`) so an AES key is created and the old one is replaced.

#### Related links

- [Microsoft Learn: Seamless single sign-on - frequently asked questions](https://learn.microsoft.com/entra/identity/hybrid/connect/how-to-connect-sso-faq)

<!--- Results --->
%TestResult%
