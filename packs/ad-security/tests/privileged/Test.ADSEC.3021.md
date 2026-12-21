Members of Group Policy Creator Owners can create Group Policy objects in the domain, and they own the GPOs they create, so they can edit them freely. A GPO does nothing until it is linked, but anyone who can link GPOs to an OU (often delegated widely) can then apply it, and its owner can change what it does at any time. Other groups also confer administrative control without being protected by Active Directory, such as groups that administer virtualisation platforms hosting domain controllers, backup systems or management tools.

This check lists direct and nested members of Group Policy Creator Owners that are not Tier 0, and the same for each group named in the `ADSEC.ReviewGroups` setting (by `sAMAccountName` or distinguished name). Use that setting for the groups that control your Tier 0 systems, for example the administrators of the hypervisors that run domain controllers. Groups that are named but not found are reported in a note.

#### Remediation action

1. Remove members who do not need to create GPOs; delegate GPO creation to a dedicated group of Tier 0 administrators.
2. For each review group, remove members outside Tier 0, or treat the remaining members, and the systems the group controls, as Tier 0 (`ADSEC.ExtraTier0Sids`).
3. Review GPOs owned by former members (`ADSEC.6003`).

#### Related links

- [Microsoft Learn: Active Directory security groups (Group Policy Creator Owners)](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-security-groups#group-policy-creator-owners)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)

<!--- Results --->
%TestResult%
