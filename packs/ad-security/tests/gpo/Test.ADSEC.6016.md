A logon script set on a user account (the **Logon script** field on the **Profile** tab, `scriptPath`) runs as that user every time they sign in, on whichever computer they use. Whoever can change the script, or replace it, therefore runs code as each of those users: as an administrator, if a Tier 0 account has the script. Scripts are normally kept in the NETLOGON share (the `scripts` folder in SYSVOL), where only administrators can change them, but permissions there drift, and some scripts point to other shares.

This check reads `scriptPath` from every enabled user account. A relative path is taken as relative to NETLOGON on the domain controller the pack reads from; a UNC path is used as it is. For each script it reads the permissions of the file and its folder and lists principals outside Tier 0 that can change the file's content, permissions or owner, replace it, create it when it is missing, or change the folder's permissions or owner, with the users who run it and the Tier 0 accounts among them. It also lists principals outside Tier 0 that own the NETLOGON folder itself or can change its permissions or create files in it. A script on a server whose name does not resolve, or on a server named by its full DNS name in a domain outside this forest, is reported too. Paths that could not be read are named, and make the result Investigate when nothing else is found. Startup, shutdown, logon and logoff scripts set by Group Policy are checked by `ADSEC.6007`.

Tier 0 principals (the groups Active Directory protects and their members, the domain controllers, and any SIDs in `ADSEC.ExtraTier0Sids`) are expected to hold these rights and are not listed; nor are SYSTEM, CREATOR OWNER and service SIDs. Deny entries are not subtracted.

#### Remediation action

1. Remove write, modify, full control, change permissions and take ownership rights from principals outside Tier 0 on each script and folder listed, and give ownership to Administrators.
2. Keep logon scripts in NETLOGON rather than on other shares, and keep the NETLOGON folder's default permissions (administrators can change it; Authenticated Users can read it).
3. Give Tier 0 accounts no logon script at all; they should sign in only to Tier 0 computers.

#### Related links

- [Microsoft Learn: Assign a logon script to a user (Active Directory Users and Computers)](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/cc770908(v=ws.11))
- [MITRE ATT&CK: Boot or Logon Initialization Scripts: Network Logon Script (T1037.003)](https://attack.mitre.org/techniques/T1037/003/)
- [MITRE ATT&CK: File and Directory Permissions Modification: Windows Permissions (T1222.001)](https://attack.mitre.org/techniques/T1222/001/)

<!--- Results --->
%TestResult%
