The directory replication extended rights on the domain object let a principal ask a domain controller to replicate directory data, as another domain controller would. With **Replicating Directory Changes All** (or **Replicating Directory Changes In Filtered Set**), that includes password hashes, among them the `krbtgt` hash. An attacker who controls such a principal can pull every credential in the domain over the network, a technique known as DCSync, without touching a domain controller's disk.

By default only domain controllers, Enterprise Domain Controllers, Administrators, Domain Admins and Enterprise Admins hold these rights. This check lists any other principal that can read secrets through replication, and marks user accounts that have a service principal name: ASD, CISA and NSA, and the ASD ISM (ISM-1933), say such accounts must never hold these rights, because their passwords can be cracked from a service ticket.

Microsoft Entra Connect's AD DS connector account (`MSOL_…` or a custom account), and the group managed service account of the Entra Cloud Sync provisioning agent, legitimately need these rights when password hash synchronisation is used. Exclude them explicitly rather than ignoring the result.

A principal shown as **Unresolved** is a SID that no longer matches an account in the domain. It is usually an account that was deleted while its grant was left behind, for example from an earlier sync agent installation. Remove the orphaned grant: if the account were restored from the Recycle Bin, it would get the rights back.

#### Remediation action

1. For each principal listed, find out why it holds replication rights and who granted them.
2. Remove grants that are not needed, from the domain object's **Security** tab in Active Directory Users and Computers (Advanced Features), or with `dsacls`:
   ```powershell
   dsacls "DC=contoso,DC=com" /R "CONTOSO\<principal>"
   ```
   `/R` removes every ACE for the principal on that object, so check what else it holds first.
3. Treat any unexplained grant as a possible compromise. Investigate the principal's recent activity, and consider resetting the `krbtgt` password twice.
4. For a legitimate account such as the Entra Connect connector, protect it as a Tier 0 account and add it to the `ADSEC.Exclusions` setting for `ADSEC.4001`.
5. Review every principal with these rights, excluded ones included, at least every 6 months, and remove those no longer needed (ASD, CISA and NSA; ISM-1934).

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1933, ISM-1934)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: dangerous permissions on naming context roots (vuln_permissions_naming_context)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_naming_context)

- [Microsoft Learn: Control access rights](https://learn.microsoft.com/windows/win32/adschema/control-access-rights)
- [Microsoft Learn: Entra Connect account permissions](https://learn.microsoft.com/entra/identity/hybrid/connect/reference-connect-accounts-permissions)
- [MITRE ATT&CK T1003.006: DCSync](https://attack.mitre.org/techniques/T1003/006/)

<!--- Results --->
%TestResult%
