Group Policy can set the members of each computer's local groups, through **Restricted Groups** or Group Policy Preferences (**Local Users and Groups**). A setting that puts Everyone, Authenticated Users, Domain Users, Domain Computers or the local Users group into the local Administrators group makes every account in the domain an administrator of every computer the GPO applies to: any phished user can then dump the credentials of anyone who signs in there and move on. On domain controllers, the local Administrators group is the domain's Administrators group, so the same setting there hands over the domain. Putting such a group into Remote Desktop Users lets everyone sign in remotely, which widens exposure to credential theft and local exploits.

This check reads the Restricted Groups settings (`[Group Membership]` in `GptTmpl.inf`, both "Members" and "Member of") and the Group Policy Preferences group items (`Groups.xml`, computer and user side) of every GPO in SYSVOL, and lists those that add Everyone, Authenticated Users, Anonymous Logon, Interactive, Users, Guests, Domain Users, Domain Guests or Domain Computers to the local Administrators or Remote Desktop Users group. Groups are matched by SID, or by their English name when the setting names them. Members being removed are not listed. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time. If a GPO's files cannot be read and nothing is found in the others, the result is Investigate, never a pass.

#### Remediation action

1. Open each GPO listed and remove the broad group from the setting (**Computer Configuration > Policies > Windows Settings > Security Settings > Restricted Groups**, or **Computer Configuration > Preferences > Control Panel Settings > Local Users and Groups**).
2. Grant local administrator rights to a group of administrators for that set of computers instead, kept separate per tier, and Remote Desktop access to the people who need it.
3. Check the computers the GPO applied to for signs of misuse while it was in place.

#### Related links

- [Microsoft Learn: Restricted Groups](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/dd277406(v=ws.10))
- [Microsoft Learn: Configure a Local Group item (Group Policy Preferences)](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/cc732525(v=ws.11))
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)
- [MITRE ATT&CK: Valid Accounts: Domain Accounts (T1078.002)](https://attack.mitre.org/techniques/T1078/002/)

<!--- Results --->
%TestResult%
