Startup and shutdown scripts set by Group Policy run as SYSTEM on every computer the GPO applies to; logon and logoff scripts run as each user who signs in. Whoever can change the script file, or the folder it is in, therefore runs code there: on domain controllers, if the GPO applies to them, or as every administrator who signs in. The same is true of a script on a server whose name no longer resolves: by default any authenticated user can register a missing name in Active Directory-integrated DNS and serve their own script under it. A script on a server in another domain outside this forest is controlled by that domain's administrators, who are outside this forest's Tier 0.

This check reads the script settings (`scripts.ini` and `psscripts.ini`, computer and user side) of every GPO in SYSVOL. For each script stored on a share, either at a UNC path or in the GPO's own folder, and for each UNC path in its parameters, it reads the permissions of the file and its folder and lists principals outside Tier 0 that can change the file's content, permissions or owner, replace it, or change the folder's permissions or owner. Scripts on the computers' local disks cannot be checked from here and are not listed. A path whose server is named by a full DNS name in a domain outside this forest is reported too, as its administrators control the file. Paths whose server could not be reached are named, and make the result Investigate when nothing else is found. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time.

Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to hold these rights and are not listed; nor are SYSTEM, CREATOR OWNER and service SIDs. Deny entries are not subtracted.

#### Remediation action

1. Keep scripts that run on servers or domain controllers in SYSVOL (the GPO's own folder or NETLOGON), where only administrators can change them, rather than on member servers' shares.
2. Remove write, modify, full control, change permissions and take ownership rights from principals outside Tier 0 on each file and folder listed, and give ownership to Administrators.
3. For a server name that does not resolve, remove the script from the GPO or correct its path, and check DNS for records registered under that name.

#### Related links

- [Microsoft Learn: Use startup, shutdown, logon and logoff scripts](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/dn789196(v=ws.11))
- [MITRE ATT&CK: Boot or Logon Initialization Scripts: Network Logon Script (T1037.003)](https://attack.mitre.org/techniques/T1037/003/)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)

<!--- Results --->
%TestResult%
