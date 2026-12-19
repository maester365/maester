5.1.5.9 (L2) Ensure user assignment is required for Microsoft administrative and developer applications

Each application that users sign in to through Microsoft Entra ID is represented in the tenant by a service principal, shown as an enterprise application. Its `appRoleAssignmentRequired` property controls who can get tokens for it. When it is `false`, the default, every user in the tenant can sign in to the application. When it is `true`, only the users and groups assigned to the application can.

This test covers the Microsoft first-party administrative and developer applications listed below. Each one must have a service principal in the tenant with **Assignment required?** set to **Yes**. Disabling sign-in for an application (`accountEnabled` set to `false`) also passes. An application without a service principal fails, because assignment cannot be required for it. The test does not evaluate who is assigned: assigning a group that contains all users defeats the recommendation.

| Application | Application ID |
| --- | --- |
| Microsoft Azure CLI | `04b07795-8ddb-461a-bbee-02f9e1bf7b46` |
| Microsoft Azure PowerShell | `1950a258-227b-4e31-a9cf-717495945fc2` |
| Microsoft SharePoint Online Management Shell | `9bc3ab49-b65d-410a-85ad-de819febfddc` |
| Aadrm Admin Powershell | `90f610bf-206d-4950-b61d-37fa6fd1b224` |
| Azure Active Directory PowerShell | `1b730954-1685-4b74-9bfd-dac224a7b894` |
| Microsoft Exchange REST API Based Powershell | `fb78d390-0c51-40cd-8e17-fdbfab77341b` |
| MS Teams Powershell Cmdlets | `12128f48-ec9e-42f0-b203-ea49fb6af367` |
| Visual Studio - Legacy | `872cd9fa-d31f-45e0-9eab-6e460a02d1f1` |
| Visual Studio | `04f0c124-f2bc-4f59-8241-bf6df9866bbd` |
| Visual Studio Code | `aebc6443-996d-45c2-90f0-388ff96faa56` |
| Microsoft Graph Command Line Tools | `14d82eec-204b-4c2f-b7e8-296a70dab67e` |

[MT.1186](https://maester.dev/docs/tests/MT.1186) checks a related but different list of applications, and also fails an application whose sign-in is disabled without assignment required.

#### Rationale

ConsentFix, also called AuthCodeFix, is a phishing technique that abuses pre-consented Microsoft applications such as Microsoft Azure CLI. The victim signs in on the genuine Microsoft sign-in page, completing MFA, then pastes the resulting localhost URL into the attacker's page. The attacker redeems the authorization code for tokens, without a password or consent prompt. Requiring user assignment stops unassigned users from getting tokens through these applications, whether through ConsentFix or stolen credentials.

#### Impact

Users who are not assigned to an application get error AADSTS50105 when they sign in to it. Before requiring assignment, review the sign-in logs of each application and assign the users who need it: administrators in roles other than Global Administrator, developers, auditors, and automation that signs in as a user. Automation that uses app-only access through its own application registration is not affected. Assign users through a group where possible; group-based assignment requires Microsoft Entra ID P1 or P2.

Once Microsoft Graph Command Line Tools requires assignment, an account that is not assigned, directly or through a group, and is not a Global Administrator can no longer sign in with Microsoft Graph PowerShell. Maester itself signs in with it unless you use your own application.

#### Remediation action

1. Connect to Microsoft Graph as at least a Cloud Application Administrator:

```powershell
Connect-MgGraph -Scopes 'Application.ReadWrite.All', 'AppRoleAssignment.ReadWrite.All'
```

2. Create any missing service principal, and record the object ID of each:

```powershell
$ids = @(
    '04b07795-8ddb-461a-bbee-02f9e1bf7b46', '1950a258-227b-4e31-a9cf-717495945fc2', '9bc3ab49-b65d-410a-85ad-de819febfddc'
    '90f610bf-206d-4950-b61d-37fa6fd1b224', '1b730954-1685-4b74-9bfd-dac224a7b894', 'fb78d390-0c51-40cd-8e17-fdbfab77341b'
    '12128f48-ec9e-42f0-b203-ea49fb6af367', '872cd9fa-d31f-45e0-9eab-6e460a02d1f1', '04f0c124-f2bc-4f59-8241-bf6df9866bbd'
    'aebc6443-996d-45c2-90f0-388ff96faa56', '14d82eec-204b-4c2f-b7e8-296a70dab67e'
)
$base = 'v1.0/servicePrincipals'
$spIds = @{}
foreach ($id in $ids) {
    $sp = (Invoke-MgGraphRequest -Uri "$base`?`$filter=appId eq '$id'").value[0]
    if (-not $sp) { $sp = Invoke-MgGraphRequest -Method POST -Uri $base -Body @{ appId = $id } }
    $spIds[$id] = $sp.id
}
```

3. Assign each group or user only the applications its members use, with the default access role:

```powershell
$principalId = '<group or user object ID>'
foreach ($appId in @('<application ID>')) {
    $spId = $spIds[$appId]
    $body = @{ principalId = $principalId; resourceId = $spId; appRoleId = '00000000-0000-0000-0000-000000000000' }
    Invoke-MgGraphRequest -Method POST -Uri "$base/$spId/appRoleAssignedTo" -Body $body
}
```

4. Confirm that every application has at least one assignment, then require assignment. An application with no assignment blocks every user except Global Administrators.

```powershell
foreach ($id in $ids) {
    Invoke-MgGraphRequest -Method PATCH -Uri "v1.0/servicePrincipals(appId='$id')" -Body @{ appRoleAssignmentRequired = $true }
}
```

To block an application that no one in the organization uses, disable sign-in instead: set `accountEnabled` to `false`, or set **Enabled for users to sign-in?** to **No** on the enterprise application.

#### Related links

* [Assignment required property](https://learn.microsoft.com/entra/identity/enterprise-apps/application-properties#assignment-required)
* [Restrict a Microsoft Entra app to a set of users](https://learn.microsoft.com/entra/identity-platform/howto-restrict-your-app-to-a-set-of-users)
* [Verify first-party Microsoft applications in sign-in reports](https://learn.microsoft.com/troubleshoot/entra/entra-id/governance/verify-first-party-apps-sign-in)
* [Enterprise applications must require explicit assignment or scoped provisioning](https://learn.microsoft.com/entra/fundamentals/zero-trust-protect-engineering-systems#enterprise-applications-must-require-explicit-assignment-or-scoped-provisioning)
* [ConsentFix debrief](https://pushsecurity.com/blog/consentfix-debrief/)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.5.9](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
