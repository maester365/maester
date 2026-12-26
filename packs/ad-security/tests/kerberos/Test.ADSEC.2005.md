When a server is retired, the delegation entries that pointed at it are often left behind. A target whose service principal name (SPN) is no longer registered is a "ghost": anyone who can register that SPN on an account they control, or create a computer with that name, receives the delegated access. By default, any user can add computers to the domain (see `ADSEC.7002`), and computer owners can set SPNs on them.

This check lists delegation targets in the connected domain for which no object has the SPN, no object has `HOST/<host>`, and no computer has that host name. Targets in other domains are not checked.

#### Remediation action

1. Remove the targets that are no longer needed from `msDS-AllowedToDelegateTo`:
   ```powershell
   Set-ADObject -Identity '<distinguished name>' -Remove @{ 'msDS-AllowedToDelegateTo' = '<service>/<host>' }
   ```
2. If the target is a DNS alias (CNAME) served by an existing account, register the SPN on that account so it cannot be claimed by another.

#### Related links

- [Microsoft Learn: Service principal names](https://learn.microsoft.com/windows/win32/ad/service-principal-names)
- [Microsoft Learn: Kerberos constrained delegation overview](https://learn.microsoft.com/windows-server/security/kerberos/kerberos-constrained-delegation-overview)

<!--- Results --->
%TestResult%
