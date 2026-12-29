Software installation through Group Policy runs the package's installer as SYSTEM on every computer the GPO applies to, and Group Policy Preferences file items copy a file from a share onto each computer, often a program, script or configuration file that then runs there. Whoever can change the package or file on its share, or replace it, therefore runs code across all those computers, including domain controllers if the GPO applies to them. The same is true of a share on a server whose name no longer resolves (any authenticated user can register a missing name in Active Directory-integrated DNS), and of a share on a server in another domain outside this forest, whose administrators are outside this forest's Tier 0.

This check reads the software installation packages of every GPO (the `msiFileList` of the `packageRegistration` objects below the GPO's directory object, computer and user side, including transforms) and the Group Policy Preferences file items (`Files.xml`, source path). For each source on a share it reads the permissions of the file and its folder and lists principals outside Tier 0 that can change the file's content, permissions or owner, replace it, or change the folder's permissions or owner. Sources on the computers' local disks are not checked. A source on a server named by its full DNS name in a domain outside this forest is reported too. Paths whose server could not be reached are named, and make the result Investigate when nothing else is found. "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time.

Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to hold these rights and are not listed; nor are SYSTEM, CREATOR OWNER and service SIDs. Deny entries are not subtracted.

#### Remediation action

1. Keep software and files deployed to servers and domain controllers on a share that only Tier 0 administrators can change, in this forest.
2. Remove write, modify, full control, change permissions and take ownership rights from principals outside Tier 0 on each file and folder listed, and give ownership to Administrators. Packaging teams can be given a separate share for staging, with packages copied to the deployment share by a Tier 0 process.
3. For a server name that does not resolve or a server outside the forest, move the package or file to a share in this forest and update the GPO.

#### Related links

- [Microsoft Learn: Use Group Policy to remotely install software](https://learn.microsoft.com/troubleshoot/windows-server/group-policy/use-group-policy-to-install-software)
- [Microsoft Learn: Configure a File item (Group Policy Preferences)](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/cc772536(v=ws.11))
- [MITRE ATT&CK: Software Deployment Tools (T1072)](https://attack.mitre.org/techniques/T1072/)
- [MITRE ATT&CK: Domain or Tenant Policy Modification: Group Policy Modification (T1484.001)](https://attack.mitre.org/techniques/T1484/001/)

<!--- Results --->
%TestResult%
