A service principal name (SPN) names a service for Kerberos. A domain controller issues a ticket for an SPN using the password of the account that holds it; when two accounts hold the same SPN, the domain controller cannot choose, and Kerberos fails for that service. Clients then often fall back to NTLM, which can be relayed and does not prove the server's identity. A duplicate SPN can also mean someone added a service's name to an account they control, to receive tickets meant for it.

This check lists SPNs held by more than one object in the connected domain, compared without regard to case. Domain controllers running Windows Server 2012 R2 or later refuse new duplicates when uniqueness checks are on (`ADSEC.7005`), but duplicates created earlier, or in other ways, remain. Duplicates across domains of the forest are not seen, because the pack reads only the connected domain.

#### Remediation action

1. Find which account should hold each SPN (usually the one the service runs as):
   ```powershell
   setspn -X -F
   ```
2. Remove the SPN from the other accounts:
   ```powershell
   setspn -D <SPN> <account>
   ```
3. Find out how any duplicate on an account you do not recognise was added.

#### Related links

- [Microsoft Learn: Service principal names](https://learn.microsoft.com/windows/win32/ad/service-principal-names)
- [Microsoft Learn: Setspn](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/cc731241(v=ws.11))
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets (T1558)](https://attack.mitre.org/techniques/T1558/)

<!--- Results --->
%TestResult%
