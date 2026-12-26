An enabled Conditional Access policy requires a built-in MFA authentication strength for all users and all resources.

A password alone is defeated by phishing, password spraying and credential stuffing. CIS v8 goes further than "require multifactor authentication": the policy must use an **authentication strength**, so that the methods users may sign in with are defined, and weak methods can be left out later without editing every policy.

The policy must include **All users** and **All resources** with no application excluded, have no condition that narrows it (platforms, locations, client apps, device filter, user or sign-in risk), require one of the built-in strengths **Multifactor authentication**, **Passwordless MFA** or **Phishing-resistant MFA**, and be enabled. If it uses another grant control as well, it must use **Require all the selected controls**. A policy with only **Require multifactor authentication**, or with a custom authentication strength, does not meet CIS v8.

User and group exclusions are not evaluated: the result lists them so you can check that they are documented and reviewed annually. Excluding the **Directory Synchronization Accounts** role is accepted. An application filter in exclude mode counts as an application exclusion.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **Conditional Access** > [**Policies**](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies) and select **New policy**.
3. Under **Users**, include **All users**. Exclude your emergency access accounts.
4. Under **Target resources**, select **All resources (formerly All cloud apps)** and add no exclusions.
5. Under **Grant**, select **Grant access**, then **Require authentication strength** and choose **Multifactor authentication** (or **Passwordless MFA** or **Phishing-resistant MFA**).
6. Set **Enable policy** to **On** (use **Report-only** first to measure the impact) and select **Create**.

#### Related links

* [Microsoft Entra admin center - Conditional Access policies](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies)
* [Conditional Access authentication strength](https://learn.microsoft.com/entra/identity/authentication/concept-authentication-strengths)
* [Require MFA for all users with Conditional Access](https://learn.microsoft.com/entra/identity/conditional-access/policy-all-users-mfa-strength)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.2.2.1](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
