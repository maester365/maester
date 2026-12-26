5.1.5.9 (L2) Ensure user assignment is required for Microsoft administrative and developer applications

Some Microsoft applications sign in with broad delegated permissions to Microsoft Graph, Azure Resource Manager, Exchange, SharePoint and Teams. By default every user can sign in to them, so an attacker who controls any one account can use these tools to enumerate the tenant or change it within that user's rights. Requiring assignment limits them to the people who need them.

CIS lists these applications:

| Application | Application ID |
| --- | --- |
| Microsoft Azure CLI | `04b07795-8ddb-461a-bbee-02f9e1bf7b46` |
| Microsoft Azure PowerShell | `1950a258-227b-4e31-a9cf-717495945fc2` |
| Microsoft SharePoint Online Management Shell | `9bc3ab49-b65d-410a-85ad-de819febfddc` |
| Aadrm Admin PowerShell (Rights Management) | `90f610bf-206d-4950-b61d-37fa6fd1b224` |
| Azure Active Directory PowerShell | `1b730954-1685-4b74-9bfd-dac224a7b894` |
| Microsoft Exchange REST API Based PowerShell | `fb78d390-0c51-40cd-8e17-fdbfab77341b` |
| Microsoft Teams PowerShell Cmdlets | `12128f48-ec9e-42f0-b203-ea49fb6af367` |
| Visual Studio - Legacy | `872cd9fa-d31f-45e0-9eab-6e460a02d1f1` |
| Visual Studio | `04f0c124-f2bc-4f59-8241-bf6df9866bbd` |
| Visual Studio Code | `aebc6443-996d-45c2-90f0-388ff96faa56` |
| Microsoft Graph Command Line Tools | `14d82eec-204b-4c2f-b7e8-296a70dab67e` |

Each must have a service principal in the tenant (an application without one is not compliant, because assignment cannot be enforced), and each service principal must have **Assignment required?** set to **Yes** or be disabled. Who is assigned is not evaluated; assigning a group that contains all users defeats the purpose.

This test runs the same check as [MT.1186](https://maester.dev/docs/tests/MT.1186) with the CIS list of applications, and accepts a disabled service principal, as CIS does.

#### Remediation action

1. Connect to Microsoft Graph with `Connect-MgGraph -Scopes "Application.ReadWrite.All"`. Assign yourself (or your administrators' group) to **Microsoft Graph Command Line Tools** first, otherwise you cannot sign in with Microsoft Graph PowerShell after it requires assignment.
2. For each application ID, create the service principal if it is missing and require assignment:

```powershell
$appId = '<application ID>'
$sp = Get-MgServicePrincipal -Filter "appId eq '$appId'"
if (-not $sp) { $sp = New-MgServicePrincipal -AppId $appId }
Update-MgServicePrincipal -ServicePrincipalId $sp.Id -AppRoleAssignmentRequired:$true
```

3. Assign the users or groups that need each tool under **Enterprise applications** > the application > **Users and groups**.

#### Related links

* [Restrict a Microsoft Entra app to a set of users](https://learn.microsoft.com/entra/identity-platform/howto-restrict-your-app-to-a-set-of-users)
* [Verify first-party Microsoft applications in sign-in reports](https://learn.microsoft.com/troubleshoot/entra/entra-id/governance/verify-first-party-apps-sign-in)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.5.9](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
