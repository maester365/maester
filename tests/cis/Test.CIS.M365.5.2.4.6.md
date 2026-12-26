5.2.4.6 (L1) Ensure self-service password reset is disabled for administrators

Administrator accounts can reset their own password through self-service password reset (SSPR), which Microsoft turns on for administrators by default. An attacker who controls an administrator's registered phone number or email address can then take over the account by resetting the password.

The recommended state is that administrators cannot use self-service password reset (`allowedToUseSSPR` is `false`). Administrators then reset each other's passwords through an administrator role instead. Keep at least two emergency access accounts so the tenant can still be recovered.

This test runs the same check as [EIDSCA.AP01](https://maester.dev/docs/tests/EIDSCA.AP01), which reads the same setting of the authorization policy. When the setting is not available in the tenant, the test is skipped.

#### Remediation action

1. Connect to Microsoft Graph with `Connect-MgGraph -Scopes "Policy.ReadWrite.Authorization"`.
2. Run the following command:

```powershell
Update-MgPolicyAuthorizationPolicy -AllowedToUseSspr:$false
```

#### Related links

* [authorizationPolicy resource type](https://learn.microsoft.com/graph/api/resources/authorizationpolicy)
* [Administrator reset policy differences](https://learn.microsoft.com/entra/identity/authentication/concept-sspr-policy#administrator-reset-policy-differences)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.2.4.6](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
