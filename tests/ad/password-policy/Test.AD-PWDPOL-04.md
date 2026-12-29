Checks the "Password must meet complexity requirements" setting of the default domain password policy.

Complexity makes passwords use three character types (uppercase, lowercase, digits, symbols) and blocks the account name in the password. Current guidance no longer recommends it. [NIST SP 800-63B-4](https://pages.nist.gov/800-63-4/sp800-63b.html) says verifiers should not impose composition rules, and the Australian ISM (ISM-2080) takes the same position. Both recommend long passwords checked against a list of banned and breached passwords, because complexity rules push users towards predictable patterns such as `Summer2026!` without making them much harder to guess.

Many control frameworks still list complexity, so this test still reports the setting:

* **Complexity enabled**: the test passes.
* **Complexity disabled**: the test asks for a review (Investigate). Confirm that the minimum length is long enough and that weak passwords are blocked another way.
* **Complexity disabled and `RequireComplexity` set**: the test fails. Set this if your policy or a control you are assessed against still requires complexity.

```json
{
  "TestSettings": [ { "Id": "AD-PWDPOL-04", "Parameters": { "RequireComplexity": true } } ]
}
```

#### Control Type

**Preventive**

#### Remediation action

If you rely on length and a banned-password list, keep complexity disabled and check the related tests below.

To enable complexity:
1. Open **Group Policy Management**.
2. Edit the **Default Domain Policy**.
3. Go to **Computer Configuration** > **Policies** > **Windows Settings** > **Security Settings** > **Account Policies** > **Password Policy**.
4. Enable **Password must meet complexity requirements**.

Fine-grained password policies apply their own complexity setting to the users and groups they target. Review them as well.

#### How the Test Works

The test reads `pwdProperties` on the domain object over LDAP. Bit 1 (`DOMAIN_PASSWORD_COMPLEX`) is set when complexity is enabled.

#### Related tests

| What | Where |
| --- | --- |
| Default domain password policy | AD-PWDPOL-01 to AD-PWDPOL-07, such as [AD-PWDPOL-03](https://maester.dev/docs/tests/AD-PWDPOL-03) (minimum length) |
| Fine-grained password policies | AD-FGPP-01 to AD-FGPP-04, such as [AD-FGPP-03](https://maester.dev/docs/tests/AD-FGPP-03) (settings of each policy) |
| Length, history and lockout against current guidance | ADSEC.7022 in the [Active Directory Security pack](https://maester.dev/docs/packs/ad-security) |
| Banned-password list (LSA password filter) | Not available yet |

#### Related links

* [NIST SP 800-63B-4: Authentication and Authenticator Management](https://pages.nist.gov/800-63-4/sp800-63b.html)
* [Strong password enforcement and Passfilt.dll](https://learn.microsoft.com/windows/win32/secmgmt/strong-password-enforcement-and-passfilt-dll)

<!--- Results --->
%TestResult%
