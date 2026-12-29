Whoever can edit a Group Policy object can run code as SYSTEM on every computer it applies to, through scheduled tasks, scripts or software installation, and can change the security settings of those computers. A GPO linked to the domain or the Domain Controllers OU therefore gives control of domain controllers. Editing a GPO's directory object also allows redirecting its file path (`gPCFileSysPath`) to a share the editor controls.

This check reads the permissions of each GPO's directory object and lists principals outside Tier 0 with full control, permission or owner rights, write access to all properties, or write access to `gPCFileSysPath`, the extension lists or the version number. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. Permissions on the GPO's files in SYSVOL are checked by `ADSEC.6014`. GPO owners are reported by `ADSEC.6003`. Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to have these rights and are not listed; nor are SELF, CREATOR OWNER and SYSTEM. Rights removed by deny entries are not subtracted.

It is rated High, the minimum the pack gives a grade 1 ANSSI rule: ANSSI rates dangerous permissions on GPOs that apply to privileged accounts at grade 1. This check lists every GPO, not only those, because a GPO can be linked at any time to where privileged accounts or Tier 0 computers pick it up; "Linked to" shows which GPOs apply to the domain or the Domain Controllers OU today, and those are the ones to fix first.

#### Remediation action

1. In Group Policy Management, open each GPO listed, Delegation tab, and remove "Edit settings" or "Edit settings, delete, modify security" from principals that should not have it.
2. Keep GPOs that apply to domain controllers editable by Tier 0 administrators only; delegate editing of other GPOs to the teams that own them, with separate GPOs per team.

#### Related links

- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)
- [ANSSI Active Directory checklist: dangerous permissions on GPOs that apply to privileged accounts (vuln_permissions_gpo_priv)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_gpo_priv)

<!--- Results --->
%TestResult%
