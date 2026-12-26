An enabled Conditional Access policy requires the phishing-resistant MFA authentication strength for every assigned administrator.

Push notifications, SMS and one-time codes can be relayed by an adversary-in-the-middle phishing site. Phishing-resistant methods bind the sign-in to the real site, so a relayed prompt does not work. Administrators are the highest-value targets, so they are the first accounts to move to these methods.

Users need a registered FIDO2 security key, Windows Hello for Business or a certificate before the policy is enabled for them, otherwise they are locked out. Roll out in report-only mode and keep emergency access accounts excluded.

The policy must use the built-in **Phishing-resistant MFA** strength, or a custom strength that allows only Windows Hello for Business, FIDO2 and multifactor certificate-based authentication (it does not need all three; any other method fails). If it also uses another grant control, it must use **Require all the selected controls**.

CIS v8 no longer names a fixed list of roles. The policy must include, under **Directory roles**, every built-in role that has a tenant-wide active or eligible assignment, and it must include every holder of a custom role, or of a role assigned to an administrative unit or a single object, as a user or through an included group (members of included groups, also nested ones, count). Role assignments to service principals and the Directory Synchronization Accounts roles are left out. Eligible (PIM) assignments are read when the tenant has Microsoft Entra ID P2 or Governance. When the members of an included group cannot be read, a role holder that is not listed by ID cannot be confirmed and the result asks for investigation.

CIS v8 allows documented resource exclusions on this policy. Maester cannot see whether an exclusion is documented, so a policy that excludes applications passes with **Investigate** and lists them. Policies with sign-in-risk or user-risk conditions are not evaluated by this test. User and group exclusions are not evaluated: the result lists them so you can check that they are documented and reviewed annually. For policies this test evaluates, a condition that narrows the policy is reported unless the check is about that condition.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **Conditional Access** > [**Policies**](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies) and select **New policy**.
3. Under **Users**, select **Directory roles** and add every built-in role that has an assignment. Add the holders of custom or scoped roles under **Users and groups**. Exclude your emergency access accounts and, if you use Microsoft Entra Connect, the **Directory Synchronization Accounts** role.
4. Under **Target resources**, select **All resources (formerly All cloud apps)**. Exclude a resource only when needed, and document the exclusion.
5. Under **Grant**, select **Grant access** and **Require authentication strength**, then choose **Phishing-resistant MFA**.
6. Set **Enable policy** to **On** (use **Report-only** first to measure the impact) and select **Create**.

#### Related links

* [Microsoft Entra admin center - Conditional Access policies](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies)
* [Require phishing-resistant multifactor authentication for administrators](https://learn.microsoft.com/entra/identity/conditional-access/policy-admin-phish-resistant-mfa)
* [Conditional Access authentication strength](https://learn.microsoft.com/entra/identity/authentication/concept-authentication-strengths)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.2.2.5](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
