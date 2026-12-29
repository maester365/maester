Microsoft Entra seamless single sign-on (SSO) uses a computer account named `AZUREADSSOACC` in each synchronised forest. Its Kerberos key is shared with Microsoft Entra ID, which uses it to decrypt the tickets that domain-joined devices send when users sign in to cloud apps. Anyone who obtains that key can forge such tickets and sign in to Entra ID as any synchronised user who does not need multifactor authentication.

Resource-based constrained delegation on `AZUREADSSOACC` lets the principals listed in its `msDS-AllowedToActOnBehalfOfOtherIdentity` obtain tickets for it on behalf of any user. Those tickets are what Entra ID accepts for seamless SSO, so the listed principals can sign in to the cloud as other users. The account never needs delegation.

#### Remediation action

1. Clear the attribute:
   ```powershell
   Set-ADComputer -Identity AZUREADSSOACC -Clear 'msDS-AllowedToActOnBehalfOfOtherIdentity'
   ```
2. Find who set it, and review the sign-ins of the principals that were listed.
3. Protect the account like Tier 0: only Tier 0 administrators should be able to change it.

#### Related links

- [Microsoft Learn: Seamless single sign-on - how it works](https://learn.microsoft.com/entra/identity/hybrid/connect/how-to-connect-sso-how-it-works)

<!--- Results --->
%TestResult%
