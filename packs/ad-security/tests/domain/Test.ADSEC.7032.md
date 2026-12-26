The WebClient service lets Windows open WebDAV paths (`\\server@80\share`) over HTTP. When it runs, an attacker who can make the computer open such a path (through the many "coercion" methods, such as the printer bug or PetitPotam, or a file pointing to a WebDAV path) gets its authentication over HTTP instead of SMB. HTTP authentication does not require signing, so the domain controller's NTLM authentication can be relayed to LDAP on another domain controller, or to AD CS web enrollment, to take over its account. Domain controllers have no need for it, and should run only the services their role needs.

This check reads the state and start mode of the WebClient service on each domain controller and lists those where it is running, or installed and not disabled (it can then be started by a trigger, for example when a WebDAV path is opened). The service is present only when the WebDAV Redirector feature or Desktop Experience is installed. It reads each server through CIM (WinRM, then DCOM) as the account the pack connected with, which needs administrator rights there. Servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. Stop and disable the WebClient service on each domain controller listed, for example with a GPO linked to the Domain Controllers OU (**Computer Configuration > Policies > Windows Settings > Security Settings > System Services > WebClient = Disabled**), or:
   ```powershell
   Stop-Service WebClient; Set-Service WebClient -StartupType Disabled
   ```
2. Remove the WebDAV Redirector feature where it was installed (`Uninstall-WindowsFeature WebDAV-Redirector`).
3. Require LDAP signing and channel binding on the domain controllers (`ADSEC.7015`, `ADSEC.7016`), which stop the relay to LDAP even when authentication is coerced.

#### Related links

- [Microsoft Support: KB5005413 Mitigating NTLM relay attacks on AD CS](https://support.microsoft.com/topic/kb5005413-mitigating-ntlm-relay-attacks-on-active-directory-certificate-services-ad-cs-3612b773-4043-4aa9-b23d-b87910cd3429)
- [ASD Information Security Manual (ISM-1926)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [MITRE ATT&CK: Forced Authentication (T1187)](https://attack.mitre.org/techniques/T1187/)

<!--- Results --->
%TestResult%
