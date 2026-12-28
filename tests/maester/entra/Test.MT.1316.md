When a Microsoft Entra ID tenant uses one or more federated domains, a compromised federated identity provider (IdP) can attempt to assert tokens for managed accounts or for accounts in another federated domain of the same tenant unless root-domain token validation is enforced.

This check inspects the tenant's `federatedTokenValidationPolicy` (`GET /beta/policies/federatedTokenValidationPolicy`) whenever the tenant has at least one verified federated domain. It passes when `validatingDomains.rootDomains` is configured to `all`, or when `allManagedAndEnumeratedFederated` / `enumerated` covers all relevant verified root domains in the tenant. The check is skipped when the tenant has no verified federated domains.

Learn more:
- [federatedTokenValidationPolicy resource type - Microsoft Graph](https://learn.microsoft.com/graph/api/resources/federatedtokenvalidationpolicy)
- [Update federatedTokenValidationPolicy - Microsoft Graph](https://learn.microsoft.com/graph/api/federatedtokenvalidationpolicy-update)

#### Remediation action

Configure the tenant's federated token validation policy to validate all root domains (`rootDomains = "all"`) using Microsoft Graph (`PUT /beta/policies/federatedTokenValidationPolicy`):

```json
{
  "validatingDomains": {
    "@odata.type": "#microsoft.graph.allDomains",
    "rootDomains": "all"
  }
}
```

If you need to roll out validation incrementally across specific domains, use `@odata.type: "#microsoft.graph.enumeratedDomains"` with `rootDomains: "allManagedAndEnumeratedFederated"` and include every verified federated root domain in `domainNames`.

<!--- Results --->
%TestResult%
