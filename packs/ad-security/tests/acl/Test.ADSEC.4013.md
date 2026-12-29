Windows Server 2025 introduced delegated managed service accounts (dMSAs), which can take over ("supersede") an existing account. In 2025, researchers showed that anyone who can create a dMSA, or fully control one, can mark it as the successor of any account, including Domain Admins, and then obtain that account's privileges and Kerberos keys ("BadSuccessor"). Creating a dMSA needs only the right to create that class of object in one OU or container, which is often delegated, sometimes widely. The attack works as soon as one domain controller runs Windows Server 2025, whether or not dMSAs are used.

This check runs when the schema has the dMSA class. It lists principals outside Tier 0 that can create dMSAs in the domain root, an OU or a default container: through create rights for dMSAs or for all classes, full control, permission or owner rights, or by owning it. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove create-all-children, full control and owner-type rights on OUs from principals outside Tier 0, or narrow them to the classes they need (for example users or computers only).
2. Install the Windows updates that address this attack on Windows Server 2025 domain controllers, and follow Microsoft's guidance for it.
3. Watch for dMSA creation and for changes to `msDS-ManagedAccountPrecededByLink`.

#### Related links

- [Microsoft Learn: Delegated Managed Service Accounts overview](https://learn.microsoft.com/windows-server/security/delegated-managed-service-accounts/delegated-managed-service-accounts-overview)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
