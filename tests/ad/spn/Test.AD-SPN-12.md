Domain administrator accounts with SPNs represent the **highest possible Kerberoasting risk**:

- **Maximum privileges**: Domain admins have unrestricted access to the entire domain
- **Golden ticket risk**: Compromising a domain admin can lead to complete domain compromise
- **Service account misuse**: Domain admin accounts should never be used as service accounts
- **Password exposure**: SPNs enable offline password cracking attempts

**Zero domain admin accounts should have SPNs configured.**

#### Control Type

**Preventive**

#### Security Recommendation

If domain admin accounts have SPNs:
- **Immediate action**: Remove all SPNs from domain admin accounts
- **Investigate**: Determine why SPNs were configured
- **Migrate services**: Move services to dedicated service accounts or gMSAs
- **Audit**: Review who has domain admin privileges
- **Monitor**: Implement alerts for SPN changes to privileged accounts

#### How the Test Works

This test identifies the Domain Admins group by its domain SID and RID 512, resolves its direct and nested user members plus the users whose primary group ID is 512 (not represented by the group's `member` attribute), and checks all of their SPNs. RID 500 alone identifies the built-in Administrator account, not the Domain Admins group. Computers, managed service accounts and foreign security principals in Domain Admins are listed as not evaluated and don't change the result. If no user member has an SPN but a member can't be resolved, or Domain Admins holds no user account, the result is marked for investigation. If the domain, group or user inventory could not be collected, the test is skipped.

#### Related Tests

- `Test-MtAdUserSpnDomainAdminDetails` - Detailed SPN information for domain admins
- `Test-MtAdUserSpnTotalCount` - Overall user SPN count
- `Test-MtAdUserSpnServiceClassCount` - Service classes on user accounts

#### Related links

- [Microsoft Defender for Identity: Unsecure account attributes](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/accounts#unsecure-account-attributes)
- [ANSSI Active Directory checkpoints: Privileged accounts with SPN](https://www.cert.ssi.gouv.fr/uploads/ad_checklist.html#vuln_spn_priv)

<!--- Results --->
%TestResult%
