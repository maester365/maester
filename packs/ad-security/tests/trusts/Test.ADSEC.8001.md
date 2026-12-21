Each trust has a shared password that the two domains change every 30 days. It protects the inter-realm Kerberos tickets that cross the trust: anyone who has it can forge tickets that the trusting domain accepts. A trust password older than 45 days means changes are failing (often because the other domain is unreachable or gone), so an old copy stays valid.

This check lists inter-domain trust accounts (`INTERDOMAIN_TRUST_ACCOUNT`, named after the trusted domain with a `$`) whose password is older than 45 days.

#### Remediation action

1. Check that the trust still works and is still needed:
   ```powershell
   Test-ComputerSecureChannel -Server <trusted domain>   # or: netdom trust <domain> /domain:<other> /verify
   ```
2. Remove trusts that are no longer needed.
3. For trusts in use, fix name resolution and connectivity between the domains, or reset the trust password on both sides with `netdom trust ... /resetOneSide`.

#### Related links

- [Microsoft Learn: How trust relationships work](https://learn.microsoft.com/entra/identity/domain-services/concepts-forest-trust)
- [MITRE ATT&CK: Trusted Relationship (T1199)](https://attack.mitre.org/techniques/T1199/)
- [ANSSI Active Directory checklist: trust account passwords unchanged for more than a year (vuln_trusts_accounts)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_trusts_accounts)

<!--- Results --->
%TestResult%
