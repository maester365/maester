An enabled Conditional Access policy sets a short sign-in frequency and turns off persistent browser sessions for every assigned administrator.

A session token that stays valid for days or survives a browser restart can be stolen and replayed on another machine. Administrators hold the most valuable sessions, so shortening how long a session lasts, and not keeping it after the browser closes, limits how long a stolen token is useful.

The policy must cover all resources with no application excluded (Microsoft Entra does not allow resource exclusions with a persistent browser session control), set a sign-in frequency of 4 hours or less, set persistent browser session to **Never persistent** and be enabled. Maester also accepts **Every time**, which is stricter than the periodic reauthentication CIS v8 describes.

CIS v8 no longer names a fixed list of roles. The policy must include, under **Directory roles**, every built-in role that has a tenant-wide active or eligible assignment, and it must include every holder of a custom role, or of a role assigned to an administrative unit or a single object, as a user or through an included group (members of included groups, also nested ones, count). Role assignments to service principals and the Directory Synchronization Accounts roles are left out. Eligible (PIM) assignments are read when the tenant has Microsoft Entra ID P2 or Governance. When the members of an included group cannot be read, a role holder that is not listed by ID cannot be confirmed and the result asks for investigation.

User and group exclusions are not evaluated: the result lists them so you can check that they are documented and reviewed annually. A condition that narrows the policy is reported unless the check is about that condition.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **Conditional Access** > [**Policies**](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies) and select **New policy**.
3. Under **Users**, select **Directory roles** and add every built-in role that has an assignment. Add the holders of custom or scoped roles under **Users and groups**. Exclude your emergency access accounts and, if you use Microsoft Entra Connect, the **Directory Synchronization Accounts** role.
4. Under **Target resources**, select **All resources (formerly All cloud apps)**.
5. Under **Session**, select **Sign-in frequency** and set it to **Periodic reauthentication** of 4 hours or less.
6. Under **Session**, select **Persistent browser session** and choose **Never persistent**.
7. Set **Enable policy** to **On** (use **Report-only** first to measure the impact) and select **Create**.

#### Related links

* [Microsoft Entra admin center - Conditional Access policies](https://entra.microsoft.com/#view/Microsoft_AAD_ConditionalAccess/ConditionalAccessBlade/~/Policies)
* [Configure adaptive session lifetime policies](https://learn.microsoft.com/entra/identity/conditional-access/howto-conditional-access-session-lifetime)
* [Conditional Access: Session controls](https://learn.microsoft.com/entra/identity/conditional-access/concept-conditional-access-session)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.2.2.4](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
