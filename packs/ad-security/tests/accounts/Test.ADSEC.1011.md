A computer account that was created in advance but never joined keeps the initial password it was given. When it was created with "Assign this computer account as a pre-Windows 2000 computer", that password is the computer's name in lower case, which anyone can guess; such accounts also have the password-not-required flag (`PASSWD_NOTREQD`). An attacker who signs in as the computer gets a domain account, and can often use it for further attacks such as resource-based constrained delegation.

This check lists enabled computer accounts that have never set a password (`pwdLastSet` is 0) or have the password-not-required flag.

#### Remediation action

1. Delete or disable pre-created computer accounts that will not be used.
2. For the rest, reset the password, which sets a random one, and clear the flag:
   ```powershell
   Set-ADAccountPassword -Identity '<name>$' -Reset -NewPassword (Read-Host -AsSecureString)
   Set-ADAccountControl -Identity '<name>$' -PasswordNotRequired $false
   ```
3. When pre-creating computer accounts, do not use the pre-Windows 2000 option.

#### Related links

- [Microsoft Learn: UserAccountControl property flags](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/useraccountcontrol-manipulate-account-properties)

<!--- Results --->
%TestResult%
