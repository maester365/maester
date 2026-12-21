A Group Policy object is stored in two places: its directory object, and its folder in SYSVOL, which holds the settings themselves (the security template, registry settings, scripts, scheduled tasks and preferences). Computers read the settings from SYSVOL, so whoever can change a GPO's files can run code as SYSTEM on every computer it applies to, without touching the directory object at all. The folder's permissions are normally kept in step with the directory object's by the Group Policy Management Console, but they can drift: a file copied in with its own permissions, a folder whose permissions were changed by hand, or a GPO restored from a backup.

This check walks the SYSVOL folder of every GPO and reads the permissions of each folder and file. It lists, per GPO, principals outside Tier 0 that hold full control, change permissions or take ownership rights, own an item, can write or append to a file, or can create files in a folder. Items that cannot be read are named, and make the result Investigate when nothing else is found. Permissions on the directory objects are checked by `ADSEC.6002`, and owners by `ADSEC.6003`.

It is rated High, the minimum the pack gives a grade 1 ANSSI rule: ANSSI rates dangerous permissions on GPOs that apply to privileged accounts at grade 1. This check lists every GPO, not only those, because a GPO can be linked at any time to where privileged accounts or Tier 0 computers pick it up; "Linked to" shows which GPOs apply to the domain or the Domain Controllers OU today, and those are the ones to fix first. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time.

Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to hold these rights and are not listed; nor are SYSTEM, CREATOR OWNER and service SIDs. Deny entries are not subtracted. A principal delegated **Edit settings** on a GPO in the Group Policy Management Console is listed here as well as by `ADSEC.6002`.

#### Remediation action

1. For a principal that should be able to edit the GPO, nothing more is needed here; review the delegation under `ADSEC.6002`.
2. Otherwise, in the Group Policy Management Console, open the GPO's **Delegation** tab and reapply its permissions, or use **Advanced** to remove the principal; the console writes matching permissions to the SYSVOL folder. Run `gpotool` or the Group Policy infrastructure status report (**Status** tab on the domain) to find GPOs whose SYSVOL permissions are out of step.
3. Remove permissions added directly to files or folders, and give ownership to Domain Admins.

#### Related links

- [Microsoft Learn: Group Policy infrastructure status](https://learn.microsoft.com/troubleshoot/windows-server/group-policy/group-policy-infrastructure-status)
- [ANSSI Active Directory checklist: dangerous permissions on GPOs that apply to privileged accounts (vuln_permissions_gpo_priv)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_permissions_gpo_priv)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)
- [MITRE ATT&CK: File and Directory Permissions Modification: Windows Permissions (T1222.001)](https://attack.mitre.org/techniques/T1222/001/)

<!--- Results --->
%TestResult%
