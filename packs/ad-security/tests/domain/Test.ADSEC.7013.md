The legacy Microsoft LAPS stores each computer's local administrator password in clear text in `ms-Mcs-AdmPwd`. Its schema extension marks the attribute confidential (`searchFlags` bit 0x80), so only principals explicitly given the "All extended rights" or control access right can read it. If the bit is removed, anyone with ordinary read permission on computer objects, often every authenticated user, can read every local administrator password.

This check passes when the attribute does not exist, or is confidential. Who has been granted read access is a separate question.

#### Remediation action

1. Set the confidential bit back on the attribute in the schema (Schema Admins needed), keeping the other bits:
   ```powershell
   $schema = (Get-ADRootDSE).schemaNamingContext
   $flags = (Get-ADObject "CN=ms-Mcs-AdmPwd,$schema" -Properties searchFlags).searchFlags
   Set-ADObject "CN=ms-Mcs-AdmPwd,$schema" -Replace @{ searchFlags = ($flags -bor 0x80) }
   ```
2. Find out who changed it, and rotate the local administrator passwords once the attribute is protected again.
3. Plan the move to Windows LAPS, which can encrypt the stored passwords.

#### Related links

- [Microsoft Learn: Windows LAPS overview](https://learn.microsoft.com/windows-server/identity/laps/laps-overview)
- [Microsoft Learn: Search-Flags attribute](https://learn.microsoft.com/windows/win32/adschema/a-searchflags)

<!--- Results --->
%TestResult%
