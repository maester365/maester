Since the May 2022 updates (KB5014754), CAs add a *security extension* (`szOID_NTDS_CA_SECURITY_EXT`, 1.3.6.1.4.1.311.25.2) to the certificates they issue, holding the SID of the account the certificate is for. Domain controllers use it for strong certificate mapping, which stops a certificate issued for one account from being used to sign in as another whose name was changed to match. A template can leave the extension out (`ADSEC.5006`, ESC9); a CA can also leave it out of every certificate, through its policy module's `DisableExtensionList`, which defeats strong mapping for the whole CA (ESC16). This is sometimes done to work around compatibility problems and then forgotten.

This check reads each CA's active policy module and lists CAs whose `DisableExtensionList` includes the security extension. It reads each enterprise CA's configuration from the registry of its server (`HKLM\SYSTEM\CurrentControlSet\Services\CertSvc\Configuration`) through CIM (WinRM, then DCOM), as the account the pack connected with, which needs administrator rights on the CA server. CA servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. On each CA listed, remove the extension from the list and restart the service:
   ```powershell
   certutil -config "<server>\<CA name>" -setreg policy\DisableExtensionList -1.3.6.1.4.1.311.25.2
   Restart-Service CertSvc
   ```
2. Make sure the domain controllers enforce strong certificate mapping (full enforcement mode).
3. Renew certificates issued while the extension was disabled.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [Microsoft Support: KB5014754 Certificate-based authentication changes on Windows domain controllers](https://support.microsoft.com/topic/kb5014754-certificate-based-authentication-changes-on-windows-domain-controllers-ad2c23b0-15d8-4340-a468-4d4f3b188f16)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
