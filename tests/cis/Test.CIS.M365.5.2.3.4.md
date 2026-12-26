Every member user has registered at least one authentication method that can satisfy multifactor authentication.

A Conditional Access policy that requires MFA only helps if users can complete it. A user who has not registered a usable method is either locked out when the policy is enforced or is excluded from it, and in both cases the account is protected by a password alone.

The test ignores the Microsoft Entra Connect synchronization account and agent users (Agent ID), which sign in with their agent's credentials and cannot register methods. In Multi-Tenant Organizations (MTO) or B2B collaboration configurations with inbound MFA trust enabled in Cross-Tenant Access Settings, external (`#EXT#`) Entra member users (`ExternalAzureAD`) whose home tenant is resolved and trusted for MFA claims are also excluded and noted in the result, since they satisfy MFA in their home tenant (resolving `ExternalAzureAD` domains uses `tenantRelationships/findTenantInformationByDomainName` with `CrossTenantInformation.ReadBasic.All` and fails safe if unavailable; non-Entra external identities such as Google or Microsoft accounts are never excluded). Emergency access accounts are still checked and labelled in the result: Microsoft requires them to complete MFA at the Azure and admin portals, so give each one a passkey (FIDO2) or certificate-based authentication.

The test reads the registration report, which can lag behind recent changes by a short time. Accounts that are not used for interactive sign-in should be reviewed and, if no longer needed, disabled or removed.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **Authentication methods** > [**User registration details**](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/AuthenticationMethodsMenuBlade/~/UserRegistrationDetails).
3. Filter on **Is MFA capable** = **No** and **User type** = **Member**.
4. Ask each listed user to register a method at [https://aka.ms/mysecurityinfo](https://aka.ms/mysecurityinfo), or enable a registration campaign or a Conditional Access policy for the security information registration user action.
5. Disable or delete accounts that are no longer in use.

#### Related links

* [Microsoft Entra admin center - User registration details](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/AuthenticationMethodsMenuBlade/~/UserRegistrationDetails)
* [Authentication methods activity](https://learn.microsoft.com/entra/identity/authentication/howto-authentication-methods-activity)
* [Nudge users to set up Microsoft Authenticator](https://learn.microsoft.com/entra/identity/authentication/how-to-mfa-registration-campaign)
* [Manage emergency access accounts in Microsoft Entra ID](https://learn.microsoft.com/entra/identity/role-based-access-control/security-emergency-access)
* [CIS Microsoft 365 Foundations Benchmark v7.0.0 - 5.2.3.4](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
