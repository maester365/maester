Service principals of applications owned by another tenant should not hold credentials.

A service principal is the local copy of an application in your tenant. When the application is registered in another tenant, by a vendor or by Microsoft, its secrets and certificates belong on the application in that tenant, and the vendor never needs one on your service principal. A credential added there lets whoever holds it sign in as the application, with every application permission and role your tenant granted it. Attackers who reached an administrator account use this to keep access after the password is reset: the sign-ins look like those of a known app.

This check reads every service principal and keeps those whose owner tenant is not your tenant, Microsoft first-party apps included, that hold a secret or certificate that has not expired. Managed identities are not listed. On a SAML application, the token signing certificate in use (the one that matches its preferred signing thumbprint) is not a sign-in credential: it is ignored, with the password that protects its private key. The result lists each credential and the application permissions granted to the app. An app that holds a sensitive Microsoft Graph application permission (such as `Directory.ReadWrite.All`, `RoleManagement.ReadWrite.Directory` or `Mail.ReadWrite`) is rated High, any other Medium.

The test also reads **Block foreign service principal credentials** in the tenant's default app management policy (`servicePrincipalRestrictions.credentials.foreignServicePrincipalCredentialAddition`, Microsoft Graph beta, `Policy.Read.All`). This restriction refuses new credentials on service principals of other tenants, and Microsoft turns it on gradually from December 7, 2026. It does not change the result, because the credentials already there stay valid, but when it is not enforced (not set yet, report mode, off, or the default policy off) the result says so.

Some Microsoft tools add a credential on a Microsoft app on purpose, such as the certificate that Exchange hybrid writes on **Office 365 Exchange Online**. Once you have confirmed such a credential, add the service principal to the `ExcludedServicePrincipals` parameter of this test. An older SAML application with no single sign-on mode set is listed with its signing certificate, for the same review.

### Remediation action:

1. Sign in to the [Microsoft Entra admin center][entra-admin-center] as at least a Cloud Application Administrator, and open each app of the result table.
2. Check with the app owner or the vendor whether the credential is expected. A vendor does not need a credential in your tenant.
3. Remove the credential. Service principal credentials are not shown in the admin center, so remove them with Microsoft Graph PowerShell, using the **Object ID** shown on the app's **Overview** page:

   ```powershell
   Connect-MgGraph -Scopes 'Application.ReadWrite.All'
   $sp = Get-MgServicePrincipal -ServicePrincipalId '<object id>'
   # On a SAML app, the signing certificate in use (Sign key, Verify key and private key password of its thumbprint) is not a sign-in credential: keep it.
   $signing = @()
   # Older SAML apps can have no PreferredSingleSignOnMode: the preferred signing thumbprint still identifies the certificate in use.
   if ($sp.PreferredSingleSignOnMode -in @('saml', $null, '') -and $sp.PreferredTokenSigningKeyThumbprint) {
       $thumbprint = "$($sp.PreferredTokenSigningKeyThumbprint)".ToUpperInvariant()
       $signing = @($sp.KeyCredentials |
           Where-Object { $_.Usage -eq 'Sign' -and $_.CustomKeyIdentifier -and [BitConverter]::ToString($_.CustomKeyIdentifier).Replace('-', '') -eq $thumbprint } |
           ForEach-Object { [Convert]::ToBase64String($_.CustomKeyIdentifier) })
   }
   $isSigning = { $_.CustomKeyIdentifier -and [Convert]::ToBase64String($_.CustomKeyIdentifier) -in $signing }
   $sp.PasswordCredentials | Where-Object { -not (& $isSigning) } |
       ForEach-Object { Remove-MgServicePrincipalPassword -ServicePrincipalId $sp.Id -KeyId $_.KeyId }
   Update-MgServicePrincipal -ServicePrincipalId $sp.Id -KeyCredentials @($sp.KeyCredentials | Where-Object $isSigning)
   ```

   On an app with no single sign-on mode, the example keeps the credentials that match the preferred signing thumbprint. If the test still lists one of them and you have confirmed it is not the signing certificate in use, remove it by its `KeyId` with `Remove-MgServicePrincipalPassword`, or update `KeyCredentials` without it.

4. Review the [service principal sign-ins][sp-sign-ins] of the app since the credential's start date, and the audit log entries that added it (**Add service principal credentials**). Treat an unexplained credential as an incident.
5. Block new ones: in **Entra ID** > **Enterprise apps** > **[Application policies][app-policies]**, under **Service principal credential restrictions**, open **Block foreign service principal credentials**, set **Status** to **On**, **Applies to** to **All service principals** and, if **Mode** is shown, **Enforce mode (block operations)**. Microsoft turns it on by default from December 7, 2026, gradually, so you can turn it on before. It blocks new credentials only: the ones this test lists stay valid until you remove them. If a legitimate process needs to add a credential to one foreign service principal, exclude that service principal rather than turning the restriction off.

   With Microsoft Graph (beta), set the restriction in the default app management policy. A PATCH replaces `servicePrincipalRestrictions` as a whole, so send back the restrictions and exceptions already there:

   ```powershell
   Connect-MgGraph -Scopes 'Policy.ReadWrite.ApplicationConfiguration'
   $uri = 'https://graph.microsoft.com/beta/policies/defaultAppManagementPolicy'
   $policy = Invoke-MgGraphRequest -Method GET -Uri $uri
   $restrictions = if ($policy.servicePrincipalRestrictions) { $policy.servicePrincipalRestrictions } else { @{} }
   if (-not $restrictions.credentials) { $restrictions.credentials = @{} }
   # Keep the exclusions and the creation date scope already set on the restriction.
   $foreign = $restrictions.credentials.foreignServicePrincipalCredentialAddition
   if (-not $foreign) { $foreign = @{}; $restrictions.credentials.foreignServicePrincipalCredentialAddition = $foreign }
   $foreign.state = 'enabled'
   # isEnabled turns on the whole default policy: review its other restrictions first if it was off.
   $body = @{ isEnabled = $true; servicePrincipalRestrictions = $restrictions } | ConvertTo-Json -Depth 10
   Invoke-MgGraphRequest -Method PATCH -Uri $uri -Body $body -ContentType 'application/json'
   ```

   The request it sends, on a policy with no other service principal restriction:

   ```http
   PATCH https://graph.microsoft.com/beta/policies/defaultAppManagementPolicy
   Content-Type: application/json

   {
     "isEnabled": true,
     "servicePrincipalRestrictions": {
       "credentials": {
         "foreignServicePrincipalCredentialAddition": { "state": "enabled" }
       }
     }
   }
   ```

### Related links

* [Restrictions on service principal credentials in Microsoft Entra ID][sp-credential-restrictions]
* [App management policies][app-management-policies]
* [Service principal sign-ins][sp-sign-ins]
* [Application and service principal objects in Microsoft Entra ID][app-objects]

[entra-admin-center]: https://entra.microsoft.com/#view/Microsoft_AAD_IAM/StartboardApplicationsMenuBlade/~/AppAppsPreview
[sp-sign-ins]: https://learn.microsoft.com/entra/identity/monitoring-health/concept-service-principal-sign-ins
[app-policies]: https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/AppPolicies.ReactView
[sp-credential-restrictions]: https://learn.microsoft.com/entra/identity-platform/service-principal-credential-restrictions
[app-management-policies]: https://learn.microsoft.com/entra/identity/enterprise-apps/configure-app-management-policies
[app-objects]: https://learn.microsoft.com/entra/identity-platform/app-objects-and-service-principals

<!--- Results --->
%TestResult%
