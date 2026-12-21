The built-in Administrator account (relative ID 500) has full control of the domain, cannot be locked out by failed sign-ins, and is often the "break glass" account. Its password tends to be set when the domain is built and then forgotten, shared among administrators, or written down. Changing it limits how long a leaked copy stays useful.

This check passes when the password is younger than the `ADSEC.AdminPasswordDays` setting (1095 days, 3 years, by default). The default follows ANSSI, which expects privileged account passwords, the built-in Administrator's included, to be renewed at least every 3 years but warns against renewing them so often that they get weaker. It applies whether or not the account is enabled, because a disabled account can be enabled again by anyone with enough rights.

#### Remediation action

1. Set a new long, random password, and store it in your privileged-access vault:
   ```powershell
   Set-ADAccountPassword -Identity '<domain SID>-500' -Reset
   ```
2. Restrict who can read the stored password, and change it after every use.
3. Set "Account is sensitive and cannot be delegated" and "Smart card is required for interactive logon" on the account, as Microsoft recommends; the smart card setting also replaces the password with a random one.

#### Related links

- [ANSSI Active Directory checklist: privileged accounts with a password unchanged for more than 3 years (vuln_password_change_priv)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_password_change_priv)
- [Microsoft Learn: Securing built-in Administrator accounts in Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-d--securing-built-in-administrator-accounts-in-active-directory)
- [ASD Information Security Manual (ISM-1953, ISM-1795)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
