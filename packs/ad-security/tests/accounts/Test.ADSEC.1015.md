The built-in Administrator account (relative ID 500) is shared, cannot be locked out by failed sign-ins and leaves no trail of which person used it. Microsoft recommends using it only for recovery, with personal administrator accounts for everyday work. Regular use also leaves its credentials on the machines it signs in to.

This check reads `lastLogonTimestamp`, which domain controllers update only when it is more than about 9 to 14 days old. A failure therefore means the account was used within roughly the last two weeks; a pass means it has not been used for at least that long, or that the most recent use has not yet been recorded.

#### Remediation action

1. Find who used the account, and why, from the security logs of the domain controllers (event 4624 for the account).
2. Give administrators personal admin accounts, and keep the built-in account for building the domain and for disaster recovery only (Microsoft). Disable it or keep its password in a vault.
3. Restrict where it can sign in, for example with "Deny log on" user rights on member servers and workstations.

#### Related links

- [Microsoft Learn: Securing built-in Administrator accounts in Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-d--securing-built-in-administrator-accounts-in-active-directory)
- [Microsoft Learn: Last-Logon-Timestamp attribute](https://learn.microsoft.com/windows/win32/adschema/a-lastlogontimestamp)

<!--- Results --->
%TestResult%
