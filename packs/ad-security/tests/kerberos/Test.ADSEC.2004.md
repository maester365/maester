Constrained delegation to `krbtgt/<domain>` lets an account obtain ticket-granting tickets on behalf of any user that can be delegated, including administrators. That is the same power as a forged ticket: whoever controls the account can act as anyone in the domain, and it is a known persistence technique. There is no legitimate reason for this configuration.

This check lists accounts, enabled or not, whose `msDS-AllowedToDelegateTo` names the `krbtgt` or `kadmin` service.

#### Remediation action

1. Remove the entries straight away:
   ```powershell
   Set-ADObject -Identity '<distinguished name>' -Remove @{ 'msDS-AllowedToDelegateTo' = 'krbtgt/<domain>' }
   ```
2. Treat the domain as possibly compromised: find who made the change and when (the `msDS-AllowedToDelegateTo` metadata and the security logs), and follow your incident response process, including resetting the krbtgt password twice.

#### Related links

- [Microsoft Learn: Kerberos constrained delegation overview](https://learn.microsoft.com/windows-server/security/kerberos/kerberos-constrained-delegation-overview)
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets: Golden Ticket (T1558.001)](https://attack.mitre.org/techniques/T1558/001/)
- [ANSSI Active Directory checklist: constrained delegation to a privileged service (vuln_delegation_a2d2)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_delegation_a2d2)

<!--- Results --->
%TestResult%
