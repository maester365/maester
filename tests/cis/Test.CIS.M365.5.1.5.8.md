5.1.5.8 (L1) Ensure Microsoft-owned service principals don't have credentials configured

Microsoft's first-party applications, such as Office 365 Exchange Online and Microsoft Graph, have service principals in every tenant. They authenticate with credentials Microsoft manages, so they never need a password or certificate added by the tenant. An attacker with application administration rights can add one, then sign in as the Microsoft application and use its broad permissions, a persistence technique that blends in with normal Microsoft traffic.

The recommended state is that no service principal owned by Microsoft (`appOwnerOrganizationId` `f8cdef31-a31e-4b4a-93e4-5f571e91255a`) has a password or key credential; expired credentials count as well. The only exception CIS accepts is a certificate on **Office 365 SharePoint Online** (`00000003-0000-0ff1-ce00-000000000000`) that is the current STS signing certificate of a SharePoint Server farm in an active hybrid configuration. Graph cannot confirm that, so such a certificate makes the result **Investigate**.

#### Remediation action

1. Connect to Microsoft Graph with `Connect-MgGraph -Scopes "Application.ReadWrite.All"`.
2. For each credential the result lists, remove it:

```powershell
$sp = Get-MgServicePrincipal -Filter "appId eq '<AppId>'"
Remove-MgServicePrincipalPassword -ServicePrincipalId $sp.Id -KeyId '<KeyId>'   # password credential
# For a certificate, remove it from keyCredentials:
$keys = $sp.KeyCredentials | Where-Object { $_.KeyId -ne '<KeyId>' }
Update-MgServicePrincipal -ServicePrincipalId $sp.Id -KeyCredentials $keys
```

3. Review the audit log for who added the credential and when, and treat an unexplained one as a possible compromise.

#### Related links

* [Securing service principals in Microsoft Entra ID](https://learn.microsoft.com/entra/architecture/service-accounts-principal)
* [servicePrincipal resource type](https://learn.microsoft.com/graph/api/resources/serviceprincipal)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.5.8](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
