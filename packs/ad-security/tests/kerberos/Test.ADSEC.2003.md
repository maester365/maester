An account allowed to delegate to a service on a domain controller (for example `cifs/`, `ldap/` or `host/` on a DC) can act as a domain administrator towards that DC. With "any authentication protocol" it can do so at will; even with "Kerberos only", the service class of a ticket can be changed, so `cifs` or `http` delegation can become `ldap` access, enough for DCSync. Anyone who controls such an account controls the domain.

This check lists enabled accounts whose `msDS-AllowedToDelegateTo` names a domain controller of the domain, by DNS or short name, and shows whether protocol transition is allowed.

#### Remediation action

1. Remove the domain controller services from the account's delegation list, or remove the delegation entirely.
2. If the delegation is truly required, the account is Tier 0: manage it like a Domain Admin, with a gMSA or long random password and only Tier 0 administrators.
3. Investigate how the delegation was set: it is a known way to keep control of a domain.

#### Related links

- [Microsoft Learn: Kerberos constrained delegation overview](https://learn.microsoft.com/windows-server/security/kerberos/kerberos-constrained-delegation-overview)
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets (T1558)](https://attack.mitre.org/techniques/T1558/)
- [ANSSI Active Directory checklist: constrained delegation to a privileged service (vuln_delegation_a2d2)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_delegation_a2d2)

<!--- Results --->
%TestResult%
