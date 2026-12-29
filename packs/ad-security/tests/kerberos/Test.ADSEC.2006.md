Resource-based constrained delegation (RBCD) is configured on the target: `msDS-AllowedToActOnBehalfOfOtherIdentity` lists the principals allowed to act on behalf of users towards it. On the `krbtgt` account, that lets the listed principals obtain ticket-granting tickets as almost any user, which is equivalent to owning the domain. It is a known persistence technique and never legitimate.

#### Remediation action

1. Clear the attribute straight away:
   ```powershell
   Set-ADUser -Identity krbtgt -Clear 'msDS-AllowedToActOnBehalfOfOtherIdentity'
   ```
2. Treat the domain as possibly compromised: find who made the change and when, investigate the principals that were listed, and follow your incident response process, including resetting the krbtgt password twice.

#### Related links

- [Microsoft Learn: Resource-based constrained delegation](https://learn.microsoft.com/windows-server/security/kerberos/kerberos-constrained-delegation-overview)
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets: Golden Ticket (T1558.001)](https://attack.mitre.org/techniques/T1558/001/)
- [ANSSI Active Directory checklist: resource-based constrained delegation to privileged services (vuln_delegation_sourcedeleg)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_delegation_sourcedeleg)

<!--- Results --->
%TestResult%
