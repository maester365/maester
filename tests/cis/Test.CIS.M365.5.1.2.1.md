5.1.2.1 (L1) Ensure 'Per-user MFA' is disabled

Per-user MFA is the legacy way to require multifactor authentication, set on each account. It predates Conditional Access, and neither security defaults nor Conditional Access are compatible with it: a user with per-user MFA enabled or enforced can end up in an authentication state that the Conditional Access policies don't describe. CIS requires MFA through Conditional Access (section 5.2.2) and per-user MFA turned off for every account.

The test reads `perUserMfaState` for every user and fails when it is `enabled` or `enforced` for any of them. Users for whom Microsoft Graph returns no or an unknown state give **Investigate**. The property comes from the user list, as the CIS audit describes; it is not documented on the user resource, so the test is skipped when Microsoft Graph does not return it.

#### Impact

Accounts that use per-user MFA must move to Conditional Access MFA. Put the Conditional Access policies in place before you disable per-user MFA, so the accounts are never without MFA.

#### Remediation action

1. Make sure Conditional Access requires MFA for these users (CIS 5.2.2.1 and 5.2.2.2).
2. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
3. Go to **Entra ID** > **Users** > **All users** and select **Per-user MFA**.
4. Select the accounts listed in the result and, under quick steps, select **Disable**.

#### Related links

* [Convert users from per-user MFA to Conditional Access](https://learn.microsoft.com/entra/identity/authentication/howto-mfa-userstates#convert-users-from-per-user-mfa-to-conditional-access)
* [Get authentication requirements (perUserMfaState)](https://learn.microsoft.com/graph/api/authentication-get?view=graph-rest-beta)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.2.1](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
