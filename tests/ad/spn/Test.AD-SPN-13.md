Detailed visibility into domain admin SPNs is critical for security incident response:

- **Immediate remediation**: Know exactly which SPNs to remove
- **Service identification**: Understand what services were improperly configured
- **Attack surface assessment**: Evaluate the scope of exposure
- **Compliance violation**: Domain admins should never have SPNs

Any SPN on a domain admin account is a critical finding requiring immediate action.

#### Control Type

**Preventive**

#### Security Recommendation

**Immediate actions required:**
1. Remove ALL SPNs from domain administrator accounts
2. Investigate how and why SPNs were configured
3. Create dedicated service accounts or gMSAs for the services
4. Review domain admin membership and remove unnecessary accounts
5. Implement monitoring for SPN changes to privileged accounts
6. Consider this a potential security incident requiring investigation

#### How the Test Works

This test identifies the Domain Admins group by its domain SID and RID 512, resolves its direct and nested user members plus the users whose primary group ID is 512 (not represented by the group's `member` attribute), and provides detailed information about every SPN configured on them, including service class, host, FQDN status, and full SPN value for remediation. RID 500 alone identifies the built-in Administrator account, not the Domain Admins group. An SPN whose service class and host can't be parsed is still counted and listed. Computers, managed service accounts and foreign security principals in Domain Admins are listed as not evaluated and don't change the result. If no user member has an SPN but a member can't be resolved, or Domain Admins holds no user account, the result is marked for investigation. If the domain, group or user inventory could not be collected, the test is skipped.

#### Related Tests

- `Test-MtAdUserSpnDomainAdminCount` - Counts SPNs on domain admins
- `Test-MtAdUserSpnTotalCount` - Overall user SPN analysis
- `Test-MtAdUserSpnUnknownDetails` - Unknown SPN details on all users

#### Related links

- [Microsoft Defender for Identity: Unsecure account attributes](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/accounts#unsecure-account-attributes)
- [ANSSI Active Directory checkpoints: Privileged accounts with SPN](https://www.cert.ssi.gouv.fr/uploads/ad_checklist.html#vuln_spn_priv)

<!--- Results --->
%TestResult%
