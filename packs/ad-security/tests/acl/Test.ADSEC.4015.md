The **Add/Remove Replica In Domain** extended right (`DS-Install-Replica`) on the domain object is what promoting a server to domain controller needs. Together with the right to change a computer account's `userAccountControl`, it also lets a principal turn an ordinary computer account into a domain controller account (`SERVER_TRUST_ACCOUNT`): that account then joins the Domain Controllers group and can replicate every password in the domain. Only Tier 0 administrators should hold it.

This check lists principals outside Tier 0 holding the right on the domain object, directly or through all extended rights or full control. Accounts already registered as domain controllers are checked by `ADSEC.9008`. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove the right from each principal listed:
   ```powershell
   dsacls "<domain DN>" /R "<DOMAIN>\<principal>"
   ```
   (`/R` removes every entry for the principal; re-grant any other rights it needs.)
2. Promote domain controllers as a Tier 0 administrator, or pre-create read-only domain controller accounts for delegated installation.

#### Related links

- [Microsoft Learn: DS-Install-Replica extended right](https://learn.microsoft.com/windows/win32/adschema/r-ds-install-replica)
- [MITRE ATT&CK: Rogue Domain Controller (T1207)](https://attack.mitre.org/techniques/T1207/)
- [ANSSI Active Directory checklist: dangerous permissions on naming context roots (vuln_permissions_naming_context)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_naming_context)

<!--- Results --->
%TestResult%
