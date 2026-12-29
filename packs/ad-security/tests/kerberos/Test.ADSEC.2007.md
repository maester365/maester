Resource-based constrained delegation (RBCD) is set on the target computer: its `msDS-AllowedToActOnBehalfOfOtherIdentity` lists the principals that may act on behalf of users towards it. On a domain controller, a listed principal can get tickets to the DC as a domain administrator, then replicate secrets or run code on it. Domain controllers have no need for RBCD.

This check lists domain controllers (writable and read-only) with the attribute set, and the principals it allows.

#### Remediation action

1. Clear the attribute on each domain controller listed:
   ```powershell
   Set-ADComputer -Identity <dc name> -Clear 'msDS-AllowedToActOnBehalfOfOtherIdentity'
   ```
2. Find who set it and why; treat an unexplained entry as a sign of compromise.
3. Check who can write this attribute on domain controllers: only Tier 0 administrators should.

#### Related links

- [Microsoft Learn: Kerberos constrained delegation overview](https://learn.microsoft.com/windows-server/security/kerberos/kerberos-constrained-delegation-overview)
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets (T1558)](https://attack.mitre.org/techniques/T1558/)
- [ANSSI Active Directory checklist: resource-based constrained delegation to privileged services (vuln_delegation_sourcedeleg)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_delegation_sourcedeleg)

<!--- Results --->
%TestResult%
