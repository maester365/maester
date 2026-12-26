`sIDHistory` keeps the SIDs an account had in a domain it was migrated from, so it keeps access to resources there. Every SID in it is added to the account's access token, exactly as if the account were that principal. An attacker who can write `sIDHistory` (it needs Domain Admin rights or replication tricks such as DCShadow) can give an ordinary account the SID of Domain Admins or the built-in Administrator and so make it privileged without any group membership.

This check lists SID history values that are a privileged SID of any domain (such as the built-in Administrator, Domain Admins, Enterprise Admins or domain controllers), a built-in group SID, a Tier 0 principal, or any SID of this same domain. Migrations never produce SIDs of the target domain, so those are always suspicious.

#### Remediation action

1. Remove the values listed (for example `Set-ADUser <account> -Remove @{ sIDHistory = '<SID>' }`, run as Domain Admin).
2. Treat each as a sign of compromise: investigate how it was written and what the account did.
3. Enable SID filtering on trusts (`ADSEC.8003`) and remove SID history no longer needed after migrations.

#### Related links

- [Microsoft Learn: SID-History attribute](https://learn.microsoft.com/windows/win32/adschema/a-sidhistory)
- [MITRE ATT&CK: Access Token Manipulation: SID-History Injection (T1134.005)](https://attack.mitre.org/techniques/T1134/005/)
- [ASD, CISA and NSA: Detecting and mitigating Active Directory compromises](https://www.cisa.gov/resources-tools/resources/detecting-and-mitigating-active-directory-compromises)
- [ASD Information Security Manual (ISM-1936)](https://github.com/AustralianCyberSecurityCentre/ism-oscal)
- [ANSSI Active Directory checklist: accounts or groups with non-compliant SID history (vuln_sidhistory_dangerous)](https://cert.cyber.gouv.fr/uploads/ad_checklist.html#vuln_sidhistory_dangerous)

<!--- Results --->
%TestResult%
