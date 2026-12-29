The built-in Guest account (relative ID 501) allows sign-in without a personal account and, by default, without a password. When it is enabled, anyone who can reach the network may be able to sign in as Guest and use whatever access the account and the Everyone group have. It is disabled by default.

#### Remediation action

Disable the account, and find out why it was enabled:

```powershell
Get-ADUser -Identity '<domain SID>-501' | Disable-ADAccount
```

#### Related links

- [Microsoft Learn: Accounts: Guest account status](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/accounts-guest-account-status)
- [Microsoft Learn: Active Directory local and domain default accounts](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-default-user-accounts)
- [ANSSI Active Directory checklist: Guest account enabled (vuln_guest)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_guest)
- [ASD Information Security Manual (ISM-0383)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
