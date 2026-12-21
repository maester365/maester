Computers that take updates from a WSUS server ask it which updates to install, and install them as SYSTEM. Over plain HTTP, anyone who can get between a computer and the WSUS server (by ARP or DNS spoofing, a rogue proxy, or a relayed request) can answer instead, offering a Microsoft-signed tool such as PsExec with their own command line as an "update". That runs code as SYSTEM on servers and domain controllers. HTTPS with the WSUS server's certificate trusted, TLS certificate pinning, and scans that use only the computer's own proxy settings close this off.

This check reads the Administrative Templates settings (`Registry.pol`) and Group Policy Preferences registry items (`Registry.xml`) on the computer side of every GPO in SYSVOL, under `HKLM\Software\Policies\Microsoft\Windows\WindowsUpdate`, and lists GPOs that:

- set the intranet update service, statistics server or alternate download server (`WUServer`, `WUStatusServer`, `UpdateServiceUrlAlternate`) to an `http://` address, unless the same GPO turns the intranet server off (`UseWUServer` = 0);
- turn off TLS certificate pinning for update scans (`DoNotEnforceEnterpriseTLSCertPinningForUpdateDetection` = 1);
- let update scans fall back to the signed-in user's proxy (`SetProxyBehaviorForUpdateDetection` = 1). "Linked to" marks GPOs linked to the domain or the Domain Controllers OU. GPOs are reported whether or not they are linked, because a GPO can be linked at any time. If a GPO's files cannot be read and nothing is found in the others, the result is Investigate, never a pass.

#### Remediation action

1. Configure the WSUS server for HTTPS (a certificate the computers trust, and SSL required on its API, ClientWebService, DSSAuthWebService, ServerSyncWebService and SimpleAuthWebService virtual directories), then run `wsusutil configuressl` with its name.
2. In each GPO listed, go to **Computer Configuration > Policies > Administrative Templates > Windows Components > Windows Update** (**Manage updates offered from Windows Server Update Service** on recent versions), set **Specify intranet Microsoft update service location** to `https://<server>:8531` for all three addresses, and leave **Do not enforce TLS certificate pinning** unchecked.
3. Set **Select the proxy behavior for Windows Update client for detecting updates** to **Only use system proxy**, or leave it not configured.

#### Related links

- [Microsoft Learn: Secure WSUS with the Secure Sockets Layer protocol](https://learn.microsoft.com/windows-server/administration/windows-server-update-services/deploy/2-configure-wsus#25-secure-wsus-with-the-secure-sockets-layer-protocol)
- [Microsoft Learn: Update Policy CSP](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-update)
- [MITRE ATT&CK: Adversary-in-the-Middle (T1557)](https://attack.mitre.org/techniques/T1557/)
- [MITRE ATT&CK: Software Deployment Tools (T1072)](https://attack.mitre.org/techniques/T1072/)

<!--- Results --->
%TestResult%
