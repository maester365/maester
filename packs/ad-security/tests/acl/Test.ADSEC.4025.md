A GPO linked to an OU applies to every user and computer in it and in the OUs below. Whoever can link a GPO there (write `gPLink`) can apply one they control, for example with a logon script or a scheduled task, to the Tier 0 accounts or computers in that OU, and have it run as those administrators wherever they sign in, including on domain controllers. Whoever can write `gPOptions` can block inheritance, so that protective GPOs linked higher up stop applying. ANSSI reports dangerous permissions on the OUs and sites that hold privileged accounts for this reason.

This check finds the OUs above each Tier 0 object (privileged groups and their members, the built-in Administrator and krbtgt) and lists principals outside Tier 0 with write access to `gPLink` or `gPOptions` on them (directly, through all properties, full control or permission rights, or as owner), inherited or not. The domain, the Domain Controllers OU and sites are checked by `ADSEC.6004`. Objects in containers such as `CN=Users` are not affected, because GPOs cannot be linked to containers. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove "Link GPOs" delegation (Group Policy Management, the OU's Delegation tab) on these OUs from principals outside Tier 0, and remove broader rights that include it.
2. Better, keep Tier 0 accounts, groups and computers in a dedicated OU tree that only Tier 0 administrators manage, apart from OUs delegated to other teams.

#### Related links

- [ANSSI Active Directory checklist: dangerous permissions on privileged object containers (vuln_permissions_gpo_container_priv)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_gpo_container_priv)
- [Microsoft Learn: Enterprise access model](https://learn.microsoft.com/security/privileged-access-workstations/privileged-access-access-model)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)

<!--- Results --->
%TestResult%
