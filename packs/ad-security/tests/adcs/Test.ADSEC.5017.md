When an enterprise CA cannot work out who a certificate request comes from, it can fall back to a *chase*: it contacts a domain controller to look the requester up again. With the policy module flag `EDITF_ENABLECHASECLIENTDC` on, which is the default for enterprise CAs, the requester can name that domain controller in the request. Before the July 14, 2026 security update the CA trusted whatever answered, so any domain user with a computer account (one they create under the default machine account quota, or one they control) could point the CA at their own host and receive a certificate for a real domain controller. With it, they can sign in as that domain controller and replicate every password hash in the domain (DCSync). Microsoft rates the vulnerability, CVE-2026-54121, Critical; working exploit code is public.

The update makes the CA check that the server it contacts is a genuine domain controller. A CA is exposed when the flag is on and the update is missing. This check reads the active policy module's `EditFlags` and the server's Windows build (`CurrentBuildNumber` and `UBR` under `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion`), and lists CAs with the flag on whose build is older than the first fixed build Microsoft publishes for that Windows Server version. CAs with the flag on and the update installed pass, and are named in a note. Windows versions older than Windows Server 2012 get no update and are listed. A build this check does not know makes the result Investigate. A researcher has reported that the fix can be held back by a Windows feature switch after the update is installed, which cannot be seen remotely; Microsoft Defender for Identity raises an alert for attempts against the CA. It reads each enterprise CA's configuration from the registry of its server (`HKLM\SYSTEM\CurrentControlSet\Services\CertSvc\Configuration`) through CIM (WinRM, then DCOM), as the account the pack connected with, which needs administrator rights on the CA server. CA servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. Install the July 14, 2026 security update, or any later cumulative update, on each CA server listed: KB5099536 (Windows Server 2025), KB5099540 (2022), KB5099538 (2019), KB5099535 (2016), KB5099444 (2012 R2) or KB5099445 (2012). Restart the server.
2. If the update cannot be installed straight away, turn the chase off as a stopgap, and turn it back on only once the update is in place. This stops enrollment that relies on chasing a requester across domains, so test it first:
   ```powershell
   certutil -config "<server>\<CA name>" -setreg policy\EditFlags -EDITF_ENABLECHASECLIENTDC
   Restart-Service CertSvc
   ```
3. Look for abuse since the exploit was published: certificates for domain controller names issued through a machine template to an account that is not a domain controller (CA events 4886 and 4887), and requests whose attributes name a domain controller (`cdc`).
4. Setting `ms-DS-MachineAccountQuota` to 0 removes one way in, but does not fix the vulnerability: an attacker who controls any computer account can still use it.

#### Related links

- [Microsoft Security Response Center: CVE-2026-54121](https://msrc.microsoft.com/update-guide/vulnerability/CVE-2026-54121)
- [Microsoft Defender blog: Detecting CVE-2026-54121 with Microsoft Defender](https://techcommunity.microsoft.com/blog/MicrosoftThreatProtectionBlog/detecting-cve-2026-54121-certighost-with-microsoft-defender/4542861)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
