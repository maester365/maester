A domain controller account has matching pieces: the writable or read-only DC flag in `userAccountControl`, the Domain Controllers or Read-only Domain Controllers primary group, and a server object in Active Directory Sites and Services. A mismatch shows a failed promotion or demotion, metadata left behind, or a computer account changed by hand to look like a domain controller. Setting the DC flag on an ordinary computer account makes it able to replicate secrets, a known persistence technique.

This check lists domain controller accounts with mismatched flags or primary group, without a server object, or disabled.

#### Remediation action

1. For a real domain controller, find and fix the cause (for example, finish or clean up a failed promotion, or run metadata cleanup for a removed DC).
2. For a computer account that is not a domain controller, remove the DC flag and set the primary group back to Domain Computers (515), and investigate who changed it.

#### Related links

- [Microsoft Learn: Clean up Active Directory domain controller server metadata](https://learn.microsoft.com/windows-server/identity/ad-ds/deploy/ad-ds-metadata-cleanup)
- [MITRE ATT&CK: Rogue Domain Controller (T1207)](https://attack.mitre.org/techniques/T1207/)
- [ANSSI Active Directory checklist: domain controllers in an inconsistent state (vuln_dc_inconsistent_uac)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_dc_inconsistent_uac)

<!--- Results --->
%TestResult%
