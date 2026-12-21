Microsoft Entra seamless single sign-on (SSO) uses a computer account named `AZUREADSSOACC` in each synchronised forest. Its Kerberos key is shared with Microsoft Entra ID, which uses it to decrypt the tickets that domain-joined devices send when users sign in to cloud apps. Anyone who obtains that key can forge such tickets and sign in to Entra ID as any synchronised user who does not need multifactor authentication.

An account with constrained delegation to one of the `AZUREADSSOACC` service principal names (such as `HTTP/autologon.microsoftazuread-sso.com`) can obtain tickets for it on behalf of other users; with "any authentication protocol" it can do so for any user at will. Entra ID accepts those tickets, so whoever controls the delegating account can sign in to cloud apps as those users. No account needs this delegation.

#### Remediation action

1. Remove the seamless SSO service principal names from the account's `msDS-AllowedToDelegateTo`:
   ```powershell
   Set-ADObject -Identity '<distinguished name>' -Remove @{ 'msDS-AllowedToDelegateTo' = 'HTTP/autologon.microsoftazuread-sso.com' }
   ```
2. Find who set it, and review the Entra ID sign-ins of affected users.

#### Related links

- [Microsoft Learn: Seamless single sign-on - how it works](https://learn.microsoft.com/entra/identity/hybrid/connect/how-to-connect-sso-how-it-works)

<!--- Results --->
%TestResult%
