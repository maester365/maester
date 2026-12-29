Clients request certificates from a CA over RPC (the ICertPassage interface). With the CA's interface flag `IF_ENFORCEENCRYPTICERTREQUEST` on, the CA refuses requests that do not use RPC packet privacy, which relayed NTLM authentication cannot provide. With it off, an attacker can relay a computer's or user's NTLM authentication to the CA over RPC and obtain a certificate in its name, as with web enrollment (`ADSEC.5014`). The flag is on by default, but is sometimes turned off for old clients that cannot encrypt requests.

This check reads each CA's `InterfaceFlags`. It reads each enterprise CA's configuration from the registry of its server (`HKLM\SYSTEM\CurrentControlSet\Services\CertSvc\Configuration`) through CIM (WinRM, then DCOM), as the account the pack connected with, which needs administrator rights on the CA server. CA servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. On each CA listed, turn the flag back on and restart the service:
   ```powershell
   certutil -config "<server>\<CA name>" -setreg CA\InterfaceFlags +IF_ENFORCEENCRYPTICERTREQUEST
   Restart-Service CertSvc
   ```
2. Replace or update the clients that needed unencrypted requests.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [Microsoft Support: KB5005413 Mitigating NTLM relay attacks on AD CS](https://support.microsoft.com/topic/kb5005413-mitigating-ntlm-relay-attacks-on-active-directory-certificate-services-ad-cs-3612b773-4043-4aa9-b23d-b87910cd3429)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
