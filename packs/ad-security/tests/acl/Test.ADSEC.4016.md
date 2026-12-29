Windows protects users' saved secrets (browser and Wi-Fi passwords, credentials, private keys) with DPAPI. In a domain, each of those secrets can also be decrypted with the domain's **DPAPI backup key**, held by the domain controllers in `CN=BCKUPKEY_...,CN=System` objects. Whoever obtains the backup key can decrypt the DPAPI secrets of every user in the domain, for good: the key is never changed. Access to these objects should be limited to the defaults (domain controllers and Domain Admins).

This check lists principals outside Tier 0 that own the backup key objects, hold control rights over them (full control, changing permissions or owner, writing properties, extended rights), or have been given explicit rights to read their properties. Domain controllers refuse permission changes on these objects over LDAP, even from Domain Admins, so an entry found here was set some other way: it is unusual and worth investigating. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Find out who added the entries, when and how. They cannot be removed with the usual directory tools either: open a case with Microsoft support to restore the default permissions.
2. If the backup key may have been read, consider every user's DPAPI-protected secrets exposed: there is no supported way to change the backup key without rebuilding the domain, so changing passwords and secrets is the remedy.

#### Related links

- [Microsoft Learn: CNG DPAPI](https://learn.microsoft.com/windows/win32/seccng/cng-dpapi)
- [MITRE ATT&CK: Credentials from Password Stores (T1555)](https://attack.mitre.org/techniques/T1555/)
- [ANSSI Active Directory checklist: dangerous permissions on DPAPI key objects (vuln_permissions_dpapi)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_dpapi)

<!--- Results --->
%TestResult%
