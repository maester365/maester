An enabled Conditional Access policy makes guest users sign in again at least every 24 hours.

Guest accounts belong to people outside the organisation, whose devices and home tenants you do not manage. A long-lived guest session that is stolen, or that stays open after the person leaves their own organisation, keeps access to your data. A short sign-in frequency for guests limits how long such a session is useful.

The policy must apply to guests: **All users**, or the guest and external user types **B2B collaboration guest users**, **Local guest users** and **Other external users** for all external organisations, with none of those types excluded. It must target **All resources**, not be narrowed by locations, platforms, devices, authentication flows, client apps or risk, set **Periodic reauthentication** to 24 hours (1 day) or less, and be enabled. A policy for all users with a frequency of 24 hours or less also meets this. Maester also accepts **Every time**, which is stricter than the periodic reauthentication CIS v8 describes. B2B direct connect users (Teams shared channels) are not covered by sign-in frequency and are not required.

CIS asks that any exclusion is documented. Maester cannot see that, so a policy that excludes applications passes with **Investigate** and lists them. User and group exclusions are not evaluated: the result lists them so you can check that they are documented and reviewed annually.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **Conditional Access** > [**Policies**](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies) and select **New policy**.
3. Under **Users**, select **Guest or external users** and check **B2B collaboration guest users**, **Local guest users** and **Other external users**, for **All** external Microsoft Entra organisations. Exclude your emergency access accounts.
4. Under **Target resources**, select **All resources (formerly All cloud apps)**.
5. Under **Session**, select **Sign-in frequency**, choose **Periodic reauthentication** and enter 24 hours or 1 day.
6. Set **Enable policy** to **On** (use **Report-only** first to measure the impact) and select **Create**.

#### Related links

* [Microsoft Entra admin center - Conditional Access policies](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies)
* [Conditional Access: users and groups (guest and external users)](https://learn.microsoft.com/entra/identity/conditional-access/concept-conditional-access-users-groups)
* [Configure adaptive session lifetime policies](https://learn.microsoft.com/entra/identity/conditional-access/howto-conditional-access-session-lifetime)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.2.2.18](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
