Since 2019, Windows blocks unconstrained (TGT) delegation across forest trusts by default: a server in one forest that is trusted for unconstrained delegation no longer receives the ticket-granting tickets of users from the other forest. Setting `CROSS_ORGANIZATION_ENABLE_TGT_DELEGATION` (0x800 of `trustAttributes`) on a trust turns that protection off. An attacker who controls any unconstrained delegation server on the other side can then capture the TGTs of users from this side, including administrators, and use them in this forest.

This check lists trusts with the attribute.

#### Remediation action

1. Replace unconstrained delegation with constrained or resource-based constrained delegation on the servers that needed it.
2. Turn TGT delegation off for the trust:
   ```powershell
   netdom trust <this domain> /domain:<other forest> /EnableTgtDelegation:No
   ```

#### Related links

- [MITRE ATT&CK: Steal or Forge Kerberos Tickets (T1558)](https://attack.mitre.org/techniques/T1558/)
- [Microsoft Learn: Trust-Attributes attribute](https://learn.microsoft.com/windows/win32/adschema/a-trustattributes)
- [ANSSI Active Directory checklist: inbound trusts with delegation (vuln_trusts_tgt_deleg)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_trusts_tgt_deleg)

<!--- Results --->
%TestResult%
