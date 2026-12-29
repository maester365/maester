Linking a Group Policy object decides where it applies. A principal that can write `gPLink` on the domain, the Domain Controllers OU or a site can link any GPO it can edit, including one it created, to every computer there, and so run code on domain controllers. Sites matter because a GPO linked to a site applies to every computer in it, domain controllers included, across all domains of the forest.

This check lists principals outside Tier 0 with write access to `gPLink` or `gPOptions` (directly, through all properties, full control or permission rights, or as owner) on the domain object, the Domain Controllers OU and each site. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

#### Remediation action

1. Remove "Link GPOs" delegation (Group Policy Management, the container's Delegation tab) at these levels from principals outside Tier 0.
2. Delegate linking at lower OUs instead, for the teams that manage those computers.

#### Related links

- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)
- [ANSSI Active Directory checklist: dangerous permissions on GPOs that apply to privileged accounts (vuln_permissions_gpo_priv)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_gpo_priv)

<!--- Results --->
%TestResult%
