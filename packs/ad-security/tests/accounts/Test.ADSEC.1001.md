The password-not-required flag (`PASSWD_NOTREQD`, value 0x20 of `userAccountControl`) lets an account be given an empty password, whatever the domain password policy says. An enabled account with this flag may be signed in to with no password at all, or with one that never met the policy, which makes it an easy first foothold. The flag is often left behind by provisioning tools and old migrations.

This check lists enabled user accounts that have the flag. Disabled accounts are left out, and so are trust accounts (the `<domain>$` accounts of incoming trusts): Windows gives them the flag and sets their password itself, when the trust is created and each time the trust password changes. A listed account does not always have an empty password, but nothing stops one from being set.

#### Remediation action

1. For each account listed, confirm with its owner whether it is still needed. Disable or delete accounts that are not.
2. Clear the flag, and set a strong password if the account may have an empty one:
   ```powershell
   Set-ADUser -Identity <sAMAccountName> -PasswordNotRequired $false
   Set-ADAccountPassword -Identity <sAMAccountName> -Reset
   ```
3. Find what sets the flag (a provisioning tool or script) and fix it so the flag does not come back.
4. If an account must keep the flag, add it to the `ADSEC.Exclusions` setting for `ADSEC.1001` and record why.

#### Related links

- [Microsoft Learn: UserAccountControl property flags](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/useraccountcontrol-manipulate-account-properties)
- [Microsoft Learn: Set-ADUser](https://learn.microsoft.com/powershell/module/activedirectory/set-aduser)

<!--- Results --->
%TestResult%
