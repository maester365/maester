Every 60 minutes, the SDProp process on the PDC emulator copies the AdminSDHolder permissions onto members of protected groups and sets their `adminCount` to 1. A member of a protected group without `adminCount` = 1 has not been processed: its permissions are still the ones inherited from its OU, where delegated users (such as the help desk) may be able to reset its password or change it.

Common causes are a membership added in the last hour, SDProp failing on the PDC emulator, or a membership given only through the primary group (which SDProp ignores; see `ADSEC.1009`). This check lists users and groups that are direct or nested members of protected groups and do not have `adminCount` = 1. Operator groups that `dSHeuristics` excludes from protection are left out (see `ADSEC.7006`).

#### Remediation action

1. Wait an hour and run the check again, to rule out a new membership.
2. If the member is still listed, look for SDProp errors in the Directory Service log of the PDC emulator, and check the object's permissions.
3. Remove members who do not need the privileged group.

#### Related links

- [Microsoft Learn: Appendix C - Protected accounts and groups in Active Directory](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-c--protected-accounts-and-groups-in-active-directory)
- [ANSSI Active Directory checklist: privileged group members with an empty or zero adminCount (vuln_privileged_members_no_admincount)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_privileged_members_no_admincount)

<!--- Results --->
%TestResult%
