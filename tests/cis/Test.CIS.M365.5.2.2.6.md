An enabled Conditional Access policy responds to high user risk by requiring risk remediation together with a built-in authentication strength, with sign-in frequency set to every time.

Microsoft Entra ID Protection marks an account as high risk when it has strong evidence that the credentials are leaked or the account is compromised. **Require risk remediation** lets the legitimate user recover on their own: after a strong sign-in, Microsoft Entra remediates the risk (a password change for a password user, revoked sessions for a passwordless user), so the attacker is left with nothing to reuse.

The policy needs Microsoft Entra ID P2 licences. It must apply to all users and all resources with no application excluded, select **High** user risk (medium or low as well is accepted), require **Require risk remediation** and **Require authentication strength** with a built-in strength (**Multifactor authentication**, **Passwordless MFA** or **Phishing-resistant MFA**) under **Require all the selected controls**, and set sign-in frequency to **Every time**. CIS v8 no longer accepts **Require password change** or **Require multifactor authentication** here, so a policy built on the earlier guidance fails until it is changed.

An application filter in exclude mode counts as an exclusion too (CIS does not mention filters; this follows the same intent). User and group exclusions are not evaluated: the result lists them so you can check that they are documented and reviewed annually. A condition that narrows the policy is reported unless the check is about that condition.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **Conditional Access** > [**Policies**](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies) and select **New policy**.
3. Under **Users**, include **All users**. Exclude your emergency access accounts.
4. Under **Target resources**, select **All resources (formerly All cloud apps)**.
5. Under **Conditions** > **User risk**, set **Configure** to **Yes** and select **High**.
6. Under **Grant**, select **Grant access**, then **Require authentication strength** with **Multifactor authentication**, **Passwordless MFA** or **Phishing-resistant MFA**, and **Require risk remediation**. Select **Require all the selected controls**.
7. Under **Session**, set **Sign-in frequency** to **Every time**.
8. Set **Enable policy** to **On** (use **Report-only** first to measure the impact) and select **Create**.

#### Related links

* [Microsoft Entra admin center - Conditional Access policies](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies)
* [Require risk remediation with Conditional Access](https://learn.microsoft.com/entra/identity/conditional-access/policy-risk-based-user)
* [Configure risk policies in Microsoft Entra ID Protection](https://learn.microsoft.com/entra/id-protection/howto-identity-protection-configure-risk-policies)
* [What is Microsoft Entra ID Protection](https://learn.microsoft.com/entra/id-protection/overview-identity-protection)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.2.2.6](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
