The tenant's app management policy should block new wildcard and plain-HTTP redirect URIs on app registrations.

A redirect URI (reply URL) is where Microsoft Entra sends the authorization code or token after a user signs in to an app. Anyone who controls an address that matches one of an app's redirect URIs can collect those codes and tokens.

- **Wildcards** such as `https://*.contoso.com/auth` match every subdomain. A dangling DNS record, an abandoned cloud site (for example a deleted `*.azurewebsites.net` app) or a shared SaaS domain where anyone can open a tenant turns into a place where an attacker receives the app's tokens. The OAuth 2.0 Security Best Current Practice (RFC 9700) requires exact redirect URI matching, and Microsoft recommends against wildcards.
- **Plain HTTP** sends codes and tokens without transport encryption. HTTP to a loopback address (`http://localhost`, `http://127.0.0.1`) is the exception for desktop and mobile apps, because the response never leaves the device (RFC 8252). Web and single-page apps shouldn't use it outside development.

Microsoft Entra app management policies can block both. This test reads the tenant default app management policy and passes when it's enabled and:

- **Block redirect URIs with wildcards** is enforced, without **Allow wildcards in all paths**.
- Plain HTTP is blocked for web and single-page app redirect URIs: **Block redirect URI schemes** is enforced with `http` blocked and only loopback addresses exempt, or **Require specific redirect URI schemes** is enforced without `http` or `*` for web and single-page apps.

Report mode doesn't block anything, so a restriction in report mode doesn't pass. The result also lists any creation-date scope that leaves older apps out, caller exclusions, and custom app management policies that turn these restrictions off for specific apps. Domain restrictions are listed but don't change the result.

The scheme and domain restrictions only check redirect URIs that are added or changed after they're turned on. When enforced, the wildcard restriction checks an app's whole redirect URI list whenever its redirect URIs are updated, so an existing wildcard URI that no exception covers stops those updates from saving until it is removed or exempted. Report mode only logs. None of them remove the redirect URIs apps already have or stop token issuance. To find unsafe redirect URIs that already exist, run the Zero Trust Assessment pack (test ZTA.21885, "App registrations use safe redirect URIs").

### Remediation action:

Start in report mode, check what would have been blocked, then enforce.

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/AppPolicies.ReactView) as at least a Security Administrator together with a Cloud Application Administrator.
2. Browse to **Entra ID** > **Enterprise apps** > **Application policies**.
3. Under **Redirect URI restrictions**, select **Block redirect URIs with wildcards**. Set **Status** to **On**, choose **Report mode (log but don't block)**, set **Applies to** to **All applications**, and leave the path exceptions off. Select **Save and close**.
4. Select **Block redirect URI schemes**. Set **Status** to **On** and **Report mode**, and set **Applies to** to **All applications**.
   - Under **Global Configuration**, add `http` to **Blocked Schemes** and leave **Exempt Formats** empty.
   - Under **Public Client Applications**, add `http://localhost` and `http://127.0.0.1` to **Exempt Formats**.
   - Leave **Only apply to apps created after** empty, so the restriction covers every app.
   - Select **Save and close**.
5. Over the next weeks, open each restriction's **Activity logs**, filter **Status** to **Would have been blocked**, and work with the app owners and deployment pipelines that show up.
6. Open each restriction again, select **Enforce mode (block operations)**, and save.

With Microsoft Graph, update `applicationRestrictions.redirectUris` on the tenant default policy. Keep the restrictions the policy already has, because a collection you send replaces the existing one. Setting `isEnabled` to `true` on a disabled policy also turns on every other restriction already in it.

```powershell
$body = @{
    isEnabled = $true
    applicationRestrictions = @{
        redirectUris = @{
            uriWithWildcard = @{
                state = 'enabled'
                excludeFormats = @{ excludeWildcardsInPath = $false; excludeWildcardsInPathWithDomains = @() }
            }
            uriWithBlockedScheme = @{
                state = 'enabled'
                blockedSchemes = @('http')
                exemptFormats = @()
                publicClient = @{ exemptFormats = @('http://localhost', 'http://127.0.0.1') }
            }
        }
    }
}
Invoke-MgGraphRequest -Method PATCH -Uri 'https://graph.microsoft.com/beta/policies/defaultAppManagementPolicy' -Body ($body | ConvertTo-Json -Depth 10)
```

To go further, **Block redirect URI domains** can block tunnelling and request-capture services (for example `ngrok-free.app`, `loca.lt`, `trycloudflare.com`, `webhook.site`), and **Require specific redirect URI domains** can limit redirect URIs to the domains your organization owns. A domain allow list also applies to desktop and mobile apps, and redirect URIs without a host can't match it, so assess it in report mode first.

### Related links

* [Microsoft Learn - Restrict redirect URIs with app management policies](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-app-management-redirect-uri-restrictions)
* [Microsoft Learn - Configure restrictions on how applications can be configured](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-app-management-policies)
* [Microsoft Learn - Redirect URI (reply URL) outline and restrictions](https://learn.microsoft.com/entra/identity-platform/reply-url)
* [Microsoft Graph - redirectUriBlockedSchemeConfiguration resource type](https://learn.microsoft.com/graph/api/resources/redirecturiblockedschemeconfiguration?view=graph-rest-beta)
* [RFC 9700 - OAuth 2.0 Security Best Current Practice](https://datatracker.ietf.org/doc/html/rfc9700)

<!--- Results --->
%TestResult%
