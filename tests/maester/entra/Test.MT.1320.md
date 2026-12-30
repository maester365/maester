When the same phone number is registered as a multifactor authentication (MFA) method across many Microsoft Entra ID user accounts, it typically indicates shared MFA devices or shared accounts. Sharing a single MFA phone number across accounts weakens individual accountability, complicates incident attribution, and increases the blast radius if that phone or SIM is lost, stolen, or compromised via SIM swapping.

This check identifies users with phone authentication methods registered via `reports/authenticationMethods/userRegistrationDetails` (requires Microsoft Entra ID P1 or P2) and reads each user's registered phone methods (`GET /v1.0/users/{id}/authentication/phoneMethods`) using batched Microsoft Graph requests. It fails if any normalized phone number is registered on more than `MaximumAccountsPerPhoneNumber` distinct user accounts (default `3`), is skipped as **NotApplicable** when no users have a phone authentication method registered, and returns **Investigate** if Microsoft Graph returns masked phone numbers (for example, when running as an Authentication Administrator instead of Global Reader).

> **Note:** This test is `LongRunning`. It reads phone authentication methods for every user who has a phone method registered, which can take longer in large tenants. Use `Invoke-Maester -IncludeLongRunning` to run it, or select it by ID (`MT.1320`).

Learn more:
- [List phoneMethods - Microsoft Graph](https://learn.microsoft.com/graph/api/authentication-list-phonemethods)
- [Authentication methods and features in Microsoft Entra ID](https://learn.microsoft.com/entra/identity/authentication/concept-authentication-methods)

#### Remediation action

1. Review each flagged phone number and the user accounts linked to it in the [Microsoft Entra admin center](https://entra.microsoft.com/#view/Microsoft_AAD_UsersAndTenants/UserManagementMenuBlade/~/AllUsers) under **Users** > *select user* > **Authentication methods**.
2. Confirm whether the accounts belong to separate individuals or represent shared/service accounts.
3. Have each individual register their own dedicated MFA method — preferably a phishing-resistant method such as passkeys (FIDO2), Windows Hello for Business, or Microsoft Authenticator instead of SMS/voice phone numbers.
4. Remove the shared phone number from accounts that should not use it, and replace shared interactive user accounts with dedicated identities or managed identities where appropriate.

<!--- Results --->
%TestResult%
