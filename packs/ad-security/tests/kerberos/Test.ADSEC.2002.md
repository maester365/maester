"Trust this user for delegation to specified services only - Use any authentication protocol" (`TRUSTED_TO_AUTH_FOR_DELEGATION`, 0x1000000 of `userAccountControl`) lets an account get a Kerberos ticket for any user to its delegation targets (S4U2Self), with no action from that user. Whoever controls the account can therefore sign in to those services as any user, including administrators who are not marked sensitive, at any time.

This check lists enabled accounts with this setting. Without it, constrained delegation only works for users who actually authenticate to the account with Kerberos.

#### Remediation action

1. Find out whether the application really needs protocol transition (usually for non-Kerberos front ends, such as forms or certificate sign-in). If not, switch to "Use Kerberos only":
   ```powershell
   Set-ADAccountControl -Identity <sAMAccountName> -TrustedToAuthForDelegation $false
   ```
2. Where it is needed, keep the delegation targets to the minimum and treat the account as a high-value asset.
3. Mark privileged accounts "Account is sensitive and cannot be delegated", or add them to Protected Users.

#### Related links

- [Microsoft Learn: Kerberos constrained delegation overview](https://learn.microsoft.com/windows-server/security/kerberos/kerberos-constrained-delegation-overview)
- [ANSSI Active Directory checklist: constrained delegation with protocol transition to a privileged service (vuln_delegation_t2a4d)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_delegation_t2a4d)
- [ASD Information Security Manual (ISM-1844)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
