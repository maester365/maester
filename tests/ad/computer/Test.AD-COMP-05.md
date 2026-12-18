SID History is an attribute used during domain migrations to maintain access to resources in the source domain. While necessary during migrations, persistent SID History on computer accounts can indicate:

- **Incomplete migrations**: Computers that were migrated but never fully transitioned
- **Security risks**: SIDs from untrusted or less-secure domains may grant unintended access
- **Directory bloat**: Unnecessary data in the directory that complicates troubleshooting
- **Audit complexity**: Makes it harder to determine effective permissions

#### Control Type

**Detective**

#### Security Recommendation

- Review computers with SID History to determine if the migration is complete
- Remove SID History attributes once systems are fully migrated and resource access is verified
- Be cautious of SID History containing SIDs from external or untrusted domains
- Document any computers that legitimately require long-term SID History

#### How the Test Works

This test counts computer objects where the `SIDHistory` attribute is populated. This attribute typically contains one or more SIDs from the computer's previous domain(s).

The default outcome is **Investigate**. If your migration policy requires no SID History on computer accounts, enable pass/fail with `Invoke-MtTest -Id AD-COMP-05 -Parameter @{ EnforceBaseline = $true }` or set `TestSettings[].Parameters.EnforceBaseline` to `true` for this ID in `maester-config.json`. The check fails if any computer account (including disabled accounts) has SID History set and passes otherwise. In baseline mode, an empty inventory or an uncollected `SIDHistory` field is **Investigate**. An unavailable inventory is an **Error**.

#### Related Tests

- [AD-COMP-04 — Enabled computers should use standard primary groups](https://maester.dev/docs/tests/AD-COMP-04): Reviews primary-group assignments as a separate computer-account configuration check.
- [AD-DCOMP-06 — No enabled computers should be stale beyond the configured threshold](https://maester.dev/docs/tests/AD-DCOMP-06): Identifies stale enabled accounts that may warrant lifecycle review, including possible migration remnants.

#### Related links

- [Microsoft Defender for Identity: Unsecure SID History attributes](https://learn.microsoft.com/defender-for-identity/security-posture-assessments/accounts#unsecure-sid-history-attributes)
- [ANSSI Active Directory checkpoints: Accounts or groups with SID history set](https://www.cert.ssi.gouv.fr/uploads/ad_checklist.html#vuln_sidhistory_present)

<!--- Results --->
%TestResult%
