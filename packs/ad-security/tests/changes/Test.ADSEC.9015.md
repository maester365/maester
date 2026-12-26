Kerberos and certificate mapping look accounts up by name, and some lookups try the user principal name (UPN) and the account name (`sAMAccountName`, with or without the trailing `$` of a computer) in turn. A UPN without an `@` suffix that equals another account's name can therefore make one account resolve as the other: attacks on certificate templates (ESC9, ESC10) and on account names (CVE-2021-42278, CVE-2021-42287) set an account's UPN or name to that of an administrator or domain controller. Normal UPNs contain an `@` and never collide with account names, which cannot contain one.

This check lists accounts whose `userPrincipalName` equals the `sAMAccountName` of a different account, with or without a trailing `$`.

#### Remediation action

1. Find out who set the UPN and when (`repadmin /showobjmeta`); treat a UPN naming an administrator or a domain controller as an incident.
2. Set the UPN back to its normal `name@suffix` form, or clear it.
3. Make sure domain controllers are in full enforcement mode for certificate mapping (KB5014754), and review who may write `userPrincipalName` (`ADSEC.4005`).

#### Related links

- [Microsoft Learn: User-Principal-Name attribute](https://learn.microsoft.com/windows/win32/adschema/a-userprincipalname)
- [Microsoft Support: KB5014754, certificate-based authentication changes on Windows domain controllers](https://support.microsoft.com/topic/kb5014754-certificate-based-authentication-changes-on-windows-domain-controllers-ad2c23b0-15d8-4340-a468-4d4f3b188f16)
- [MITRE ATT&CK: Valid Accounts: Domain Accounts (T1078.002)](https://attack.mitre.org/techniques/T1078/002/)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
