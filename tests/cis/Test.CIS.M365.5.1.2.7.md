5.1.2.7 (L1) Ensure self-service sign-up for email-based subscriptions is disabled

Users can sign up for some Microsoft services, such as trials and free subscriptions, with their work email address without an administrator. Each sign-up can bring new apps and data stores into the tenant that nobody in IT knows about.

The recommended state is that users cannot sign up for email-based subscriptions themselves (`allowedToSignUpEmailBasedSubscriptions` is `false`).

This test runs the same check as [EIDSCA.AP05](https://maester.dev/docs/tests/EIDSCA.AP05), which reads the same setting of the authorization policy.

#### Remediation action

1. Connect to Microsoft Graph with `Connect-MgGraph -Scopes "Policy.ReadWrite.Authorization"`.
2. Run the following command:

```powershell
Update-MgPolicyAuthorizationPolicy -AllowedToSignUpEmailBasedSubscriptions:$false
```

To find out which self-service sign-ups happened before, review the **Self-service sign-up** entries in the Microsoft 365 admin center.

#### Related links

* [authorizationPolicy resource type](https://learn.microsoft.com/graph/api/resources/authorizationpolicy)
* [What is self-service sign-up for Microsoft Entra ID?](https://learn.microsoft.com/entra/external-id/self-service-sign-up-overview)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.2.7](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
