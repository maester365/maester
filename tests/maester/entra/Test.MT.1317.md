Multitenant applications (`signInAudience` set to `AzureADMultipleOrgs` or `AzureADandPersonalMicrosoftAccount`) allow sign-in from external Microsoft Entra tenants. Most organizations do not publish SaaS applications to other tenants and should block creating or promoting apps to multitenant by default, granting exceptions only to approved users or pipelines.

This check inspects the tenant default app management policy (`GET /beta/policies/defaultAppManagementPolicy`) and passes when:

- The tenant default app management policy is enabled (`isEnabled = true`).
- The multitenant audience restriction (`applicationRestrictions.audiences.azureAdMultipleOrgs`) is enforced (`state = "enabled"`).

Report mode (`audit`) only logs and does not block multitenant app creation, so it does not pass. The result also shows the personal Microsoft account restriction (`personalMicrosoftAccount`) for visibility, any creation-date scope (`restrictForAppsCreatedAfterDateTime`), approved caller exemptions (`excludeActors`), and any enabled custom app management policies that weaken this restriction for specific applications.

### Remediation action

Start in report mode to identify teams or pipelines that legitimately create multitenant apps, exempt approved callers with custom security attributes if needed, and then switch to enforce mode.

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/AppPolicies.ReactView) as at least a Security Administrator and Cloud Application Administrator.
2. Browse to **Entra ID** > **Enterprise apps** > **Application policies**.
3. Enable the multitenant audience restriction in **Enforce mode** and configure custom security attribute caller exemptions (`excludeActors`) for approved developers or deployment principals if your organization publishes multitenant apps.

With Microsoft Graph, update `applicationRestrictions.audiences` on the tenant default policy. Preserve any other restrictions already configured on the policy before patching.

```powershell
$body = @{
    isEnabled = $true
    applicationRestrictions = @{
        audiences = @{
            azureAdMultipleOrgs = @{
                state = 'enabled'
            }
        }
    }
}
Invoke-MgGraphRequest -Method PATCH -Uri 'https://graph.microsoft.com/beta/policies/defaultAppManagementPolicy' -Body ($body | ConvertTo-Json -Depth 10)
```

### Related links

* [Microsoft Learn - Configure restrictions on how applications can be configured](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-app-management-policies)
* [Microsoft Graph - audiencesConfiguration resource type](https://learn.microsoft.com/graph/api/resources/audiencesconfiguration?view=graph-rest-beta)
* [Microsoft Graph - audienceRestriction resource type](https://learn.microsoft.com/graph/api/resources/audiencerestriction?view=graph-rest-beta)

<!--- Results --->
%TestResult%
