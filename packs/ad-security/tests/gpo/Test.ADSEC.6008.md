Group Policy Preferences can place shortcuts on desktops and in Start menus. A shortcut whose target is a program on a share runs that program as whoever opens it. If someone outside Tier 0 can change the program, or the folder it is in, they run code as every user who opens the shortcut, administrators included. If the target's server name no longer resolves, any authenticated user can usually register the name in Active Directory-integrated DNS and serve their own program.

This check reads the shortcut settings (`Shortcuts.xml`, computer and user side) of every GPO in SYSVOL. For each target on a share (a UNC path, in the target or its arguments), it reads the permissions of the file and its folder and lists principals outside Tier 0 that can change or replace it, and targets whose server name does not resolve. Web links and targets on the computers' local disks are not checked. A path whose server is named by a full DNS name in a domain outside this forest is reported too, as its administrators control the file. Paths whose server could not be reached are named, and make the result Investigate when nothing else is found. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time.

Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are not listed; nor are SYSTEM, CREATOR OWNER and service SIDs. Deny entries are not subtracted.

#### Remediation action

1. Remove write, modify, full control, change permissions and take ownership rights from principals outside Tier 0 on each target and its folder; software shares should be read-only for users.
2. For a server name that does not resolve, remove or correct the shortcut, and check DNS for records registered under that name.

#### Related links

- [Microsoft Learn: Configure a shortcut item](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/cc753580(v=ws.11))
- [MITRE ATT&CK: Boot or Logon Autostart Execution: Shortcut Modification (T1547.009)](https://attack.mitre.org/techniques/T1547/009/)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)

<!--- Results --->
%TestResult%
