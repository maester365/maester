An enabled Conditional Access policy requires a phishing-resistant authentication strength for all users and all resources.

Push notifications, SMS and one-time codes can be relayed by an adversary-in-the-middle phishing site. Phishing-resistant methods bind the sign-in to the real site, so a relayed prompt does not work.

The policy must include **All users** and **All resources** with no application excluded, have no condition that narrows it, require an authentication strength that allows only **Windows Hello for Business** (or platform credential), **passkeys (FIDO2)** and **certificate-based authentication (multifactor)**, and be enabled. The built-in **Phishing-resistant MFA** strength meets this; a custom strength does too when it allows nothing else. If the policy uses another grant control as well, it must use **Require all the selected controls**.

Every user needs a registered phishing-resistant method before the policy is enabled for them, otherwise they are locked out. Roll out in report-only mode, give users a way to register (for example a temporary access pass), and keep emergency access accounts excluded. User and group exclusions are not evaluated: the result lists them so you can check that they are documented and reviewed annually. Excluding the **Directory Synchronization Accounts** role is accepted.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **Conditional Access** > [**Policies**](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies) and select **New policy**.
3. Under **Users**, include **All users**. Exclude your emergency access accounts and, if you use Microsoft Entra Connect, the **Directory Synchronization Accounts** role.
4. Under **Target resources**, select **All resources (formerly All cloud apps)** and add no exclusions.
5. Under **Grant**, select **Grant access**, then **Require authentication strength** and choose **Phishing-resistant MFA**.
6. Set **Enable policy** to **On** (use **Report-only** first to measure the impact) and select **Create**.

#### Related links

* [Microsoft Entra admin center - Conditional Access policies](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies)
* [Conditional Access authentication strength](https://learn.microsoft.com/entra/identity/authentication/concept-authentication-strengths)
* [Plan a phishing-resistant passwordless authentication deployment](https://learn.microsoft.com/entra/identity/authentication/how-to-plan-prerequisites-phishing-resistant-passwordless-authentication)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.2.2.2](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
