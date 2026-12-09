App registrations should not allow access tokens through the implicit grant flow.

With **Access tokens (used for implicit flows)** turned on, an app registration can get access tokens straight from the authorization endpoint (`response_type=token`). The token comes back in the redirect URL, so it lands in the browser's address bar and history, within reach of any script on the page. Microsoft recommends against the implicit grant flow: single-page apps on MSAL.js 2.0 or later use the authorization code flow with PKCE, which keeps tokens out of the URL.

The setting often stays on after a test. The Microsoft walkthroughs that test a user flow with `https://jwt.ms` as the redirect URI turn on both implicit grant check boxes and ask you to turn them off before the app goes to production. Nothing turns them off for you, and the app keeps working either way.

This check fails when an app registration has access token issuance turned on. In the list of failing app registrations, redirect URIs that point to a token viewer (`https://jwt.ms` or `https://jwt.io`) are marked. **ID tokens (used for implicit and hybrid flows)** don't fail the check, because web apps that use the hybrid flow (`response_type=code id_token`) need them. App registrations that allow only ID tokens and redirect to a token viewer are listed separately as likely test leftovers.

#### Remediation action

1. In **Entra ID**, navigate to **[App registrations](https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade)** and open an app registration listed below.
2. If it was only set up to test a user flow, delete it.
3. If it's a single-page app that still uses the implicit flow, move it to the authorization code flow with PKCE (MSAL.js 2.0 or later) and its redirect URIs to the **Single-page application** platform. Keep the redirect URIs of a server-side web app on the **Web** platform: Microsoft Entra ID only redeems a code for a single-page application redirect URI in a browser request that carries an `Origin` header.
4. Open **Authentication** (the **Settings** tab in the new experience). Under **Implicit grant and hybrid flows**, clear **Access tokens (used for implicit flows)**, and clear **ID tokens** too unless the app uses the hybrid flow. Select **Save**.

Clearing the setting turns the implicit flow off for every app that uses this app registration, so update them all first.

#### Related links

* [Microsoft identity platform and OAuth 2.0 implicit grant flow](https://learn.microsoft.com/entra/identity-platform/v2-oauth2-implicit-grant-flow)
* [Migrate a JavaScript single-page app from implicit grant to auth code flow](https://learn.microsoft.com/entra/identity-platform/migrate-spa-implicit-to-auth-code)
* [OAuth 2.0 authorization code flow: Redirect URIs for single-page apps](https://learn.microsoft.com/entra/identity-platform/v2-oauth2-auth-code-flow#redirect-uris-for-single-page-apps-spas)
* [Azure AD B2C: Register a single-page application, Enable the implicit grant flow](https://learn.microsoft.com/azure/active-directory-b2c/tutorial-register-spa#enable-the-implicit-grant-flow)
* [RFC 9700, Best Current Practice for OAuth 2.0 Security: Implicit Grant](https://datatracker.ietf.org/doc/html/rfc9700#name-implicit-grant)

<!--- Results --->
%TestResult%
