- DNS host names (the `dNSHostName` attribute) are essential for proper Active Directory functionality, particularly for Kerberos authentication and service principal name (SPN) registration.

**Security Implications:**
- **Kerberos Authentication**: Required for proper Kerberos ticket requests
- **SPN Registration**: Service Principal Names depend on valid DNS host names
- **Name Resolution**: Critical for service discovery and connectivity
- **Certificate Management**: SSL/TLS certificates often depend on DNS names

**Missing DNS Host Names May Indicate:**
- Improper computer provisioning
- Legacy systems from older AD versions
- Configuration errors during domain join
- Incomplete computer account setup

#### Control Type

**Operational**

#### Security Recommendation

1. **Ensure Proper Configuration**:
   - All computers should have valid DNS host names
   - DNS names should match the computer's actual network name
   - Regular validation of DNS registration

2. **DNS Integration**:
   - Enable dynamic DNS updates for domain members
   - Verify DNS records match AD computer accounts
   - Monitor for DNS registration failures

3. **Remediation**:
   - Update computers missing DNS host names
   - Delete stale computer accounts without DNS names
   - Investigate provisioning process if widespread issue

#### How the Test Works

This test counts computers with and without the `dNSHostName` attribute populated and reports:
- Total computers
- Computers with DNS host names
- Computers without DNS host names
- Percentage coverage

The default outcome is **Investigate**. If your provisioning policy requires a DNS host name on every computer account, enable pass/fail with `Invoke-MtTest -Id AD-DCOMP-07 -Parameter @{ RequireDnsHostName = $true }` or set `TestSettings[].Parameters.RequireDnsHostName` to `true` for this ID in `maester-config.json`. The check fails if any computer account (including disabled accounts) has an empty or unset host name and passes otherwise. It does not check whether the name resolves. In baseline mode, an empty inventory or an uncollected `dNSHostName` field is **Investigate**. An unavailable inventory is an **Error**.

#### Related Tests

- [AD-DCOMP-08 — Computer DNS zone count should be investigated](https://maester.dev/docs/tests/AD-DCOMP-08): Groups computer host names by DNS suffix, adding zone-level context to this check's host-name coverage count.
- [AD-SPN-01 — Computer SPN service class count should be retrievable](https://maester.dev/docs/tests/AD-SPN-01): Counts computer SPN service classes, providing a complementary view of service identities rather than checking the same DNS host-name setting.

<!--- Results --->
%TestResult%
