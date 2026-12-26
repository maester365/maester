A group managed service account's password is not stored: domain controllers compute it from a KDS root key (`msKds-ProvRootKey` objects in the configuration partition) and the account's own identifiers, and hand it to the principals named in its `msDS-GroupMSAMembership`. Two kinds of permission therefore give away gMSA passwords:

- **On the KDS root keys.** Whoever can read a root key's `msKds-RootKeyData` can compute, offline and at any time, the password of every gMSA derived from it, in every domain of the forest ("Golden gMSA"); whoever controls a key or its container can change that. Root keys are rarely replaced, and the attack leaves no trace on the accounts.
- **On each gMSA.** Whoever can write `msDS-GroupMSAMembership` (or all properties, or the permissions or owner) can add themselves to the principals allowed to retrieve the password, then read it and act as the gMSA.

This check reads the permissions of the Master Root Keys container, each KDS root key and every gMSA in the domain, and lists principals outside Tier 0 with those rights: reading `msKds-RootKeyData` (or all properties) on a key; full control, changing permissions or owner, writing properties, or owning a key or the container, or creating keys in it; and full control, changing permissions or owner, writing `msDS-GroupMSAMembership` or all properties, or owning a gMSA. Which principals may retrieve each gMSA's password is `ADSEC.1017`. ANSSI rates dangerous permissions on gMSA key objects at its highest level. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove each unexpected permission on the KDS root keys. ANSSI recommends restoring the schema defaults: `dsacls "<distinguished name>" /S /T`.
2. If a principal outside Tier 0 could read a root key, treat every gMSA derived from it as exposed: create a new root key (`Add-KdsRootKey`), and once it is in use recreate the gMSAs, since their passwords stay derivable from the old key.
3. On each gMSA, remove the permission or narrow it to the team that manages the service, and treat that team as able to act as the gMSA.

#### Related links

- [ANSSI Active Directory checklist: dangerous permissions on gMSA key objects (vuln_permissions_gmsa_keys)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_gmsa_keys)
- [Microsoft Learn: Create the Key Distribution Services KDS Root Key](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/group-managed-service-accounts/group-managed-service-accounts/create-the-key-distribution-services-kds-root-key)
- [MITRE ATT&CK: Credentials from Password Stores (T1555)](https://attack.mitre.org/techniques/T1555/)
- [MITRE ATT&CK: Account Manipulation (T1098)](https://attack.mitre.org/techniques/T1098/)

<!--- Results --->
%TestResult%
