Kerberos constrained delegation lets an account act as any user (other than protected accounts) towards the services listed in its `msDS-AllowedToDelegateTo`. Anyone who controls such an account, for example by knowing its password or by being an administrator of the computer, can reach those services as a domain administrator. The delegation is only as safe as the account that holds it.

This check lists every enabled account with constrained delegation, so the list can be reviewed. Domain controller accounts are marked: a domain controller should never hold constrained delegation, because whoever controls the domain controller already controls the domain and the delegation only widens what a stolen domain controller key can reach. Delegation to sensitive targets is reported more strongly by `ADSEC.2002` (any authentication protocol), `ADSEC.2003` (domain controller services), `ADSEC.2004` (krbtgt) and `ADSEC.2005` (services that no longer exist). Add accounts you have reviewed to `ADSEC.Exclusions` for `ADSEC.2001`.

#### Remediation action

1. For each account, confirm with the application owner that the delegation is still needed and that each listed service is required.
2. Remove services that are not needed:
   ```powershell
   Set-ADObject -Identity '<distinguished name>' -Remove @{ 'msDS-AllowedToDelegateTo' = '<service>/<host>' }
   ```
3. Protect the accounts that keep delegation as Tier 0 or Tier 1 assets: long random passwords or gMSAs, and limited administrators.
4. Mark privileged accounts "Account is sensitive and cannot be delegated" (see `ADSEC.2008`).

#### Related links

- [Microsoft Learn: Kerberos constrained delegation overview](https://learn.microsoft.com/windows-server/security/kerberos/kerberos-constrained-delegation-overview)
- [MITRE ATT&CK: Steal or Forge Kerberos Tickets (T1558)](https://attack.mitre.org/techniques/T1558/)
- [ANSSI Active Directory checklist: constrained delegation to a privileged service (vuln_delegation_a2d2)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_delegation_a2d2)
- [ASD Information Security Manual (ISM-1844)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)

<!--- Results --->
%TestResult%
