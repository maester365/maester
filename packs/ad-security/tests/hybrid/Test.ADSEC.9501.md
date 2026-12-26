Microsoft Entra seamless single sign-on (SSO) uses a computer account named `AZUREADSSOACC` in each synchronised forest. Its Kerberos key is shared with Microsoft Entra ID, which uses it to decrypt the tickets that domain-joined devices send when users sign in to cloud apps. Anyone who obtains that key can forge such tickets and sign in to Entra ID as any synchronised user who does not need multifactor authentication.

Microsoft recommends rolling over this key at least every 30 days. This check passes when the account's password is younger than 30 days.

#### Remediation action

Roll over the key from the Microsoft Entra Connect server, with the AzureADSSO module, then schedule it:

```powershell
Import-Module 'C:\Program Files\Microsoft Azure Active Directory Connect\AzureADSSO.psd1'
New-AzureADSSOAuthenticationContext
Update-AzureADSSOForest -OnPremCredentials (Get-Credential)
```

#### Related links

- [Microsoft Learn: Seamless single sign-on - frequently asked questions (roll over the Kerberos decryption key)](https://learn.microsoft.com/entra/identity/hybrid/connect/how-to-connect-sso-faq)

<!--- Results --->
%TestResult%
