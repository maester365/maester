`pwdLastSet` records when an account's password was last set, and is what password expiry, reports and audits rely on. It can be changed without changing the password: ticking "User must change password at next logon" sets it to 0, and unticking it again sets it to the current time. The account then looks as if its password had just been changed, and its expiry starts over, while the old password keeps working. Administrators sometimes do this to avoid changing a service account's password; an attacker can do it to keep a known password from expiring.

This check compares, in each account's replication metadata, when `pwdLastSet` last changed with when the password itself (`unicodePwd`) last changed, and lists accounts where the first is more than two minutes later. It covers enabled Tier 0 user accounts, accounts with `adminCount` set, and user accounts with a service principal name: the accounts whose passwords matter most and are most often handled this way. Set `ADSEC.PasswordAgeResetAllUsers` to true to check every enabled user account instead; that reads the replication metadata of each one, so it is slow in large domains. Accounts currently set to change their password at next sign-in are not listed.

#### Remediation action

1. Change the password of each account listed, so it is new as well as recorded as new.
2. Find out who reset the password age, from the domain controller in the result (security event 4738, with "Password Last Set" changed).
3. For service accounts, prefer group managed service accounts, which change their passwords automatically.

#### Related links

- [Microsoft Learn: Pwd-Last-Set attribute](https://learn.microsoft.com/windows/win32/adschema/a-pwdlastset)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
