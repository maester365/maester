A CA's own permissions, kept on the CA server, decide who administers it. **Manage CA** lets a principal change the CA's configuration: turn on `EDITF_ATTRIBUTESUBJECTALTNAME2` (`ADSEC.5012`), publish any template, or make itself a certificate manager. **Manage Certificates** lets it approve pending requests and reissue failed ones, so it can approve a request for an administrator's certificate that a template held for approval. Either leads to a certificate that signs in as any account. These rights belong to Tier 0 alone.

This check decodes each CA's permissions (the `Security` value of its configuration) and lists principals outside Tier 0 that hold either right. Tier 0 principals and SYSTEM are not listed; the CA server's local Administrators group counts as Tier 0, because the CA server itself is. It reads each enterprise CA's configuration from the registry of its server (`HKLM\SYSTEM\CurrentControlSet\Services\CertSvc\Configuration`) through CIM (WinRM, then DCOM), as the account the pack connected with, which needs administrator rights on the CA server. CA servers that cannot be read are named, and make the result Investigate when nothing else is found. To leave out the checks that contact servers, exclude the tag `Remote`.

#### Remediation action

1. On each CA listed, open the Certification Authority console, the CA's **Properties > Security** tab, and remove **Manage CA** and **Issue and Manage Certificates** from the principals listed.
2. If certificate managers are needed, restrict them to specific templates (**Certificate Managers** tab) and treat them as Tier 0.

#### Related links

- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1927)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [SpecterOps: Certified Pre-Owned](https://specterops.io/blog/2021/06/17/certified-pre-owned/)
- [MITRE ATT&CK: Steal or Forge Authentication Certificates (T1649)](https://attack.mitre.org/techniques/T1649/)

<!--- Results --->
%TestResult%
