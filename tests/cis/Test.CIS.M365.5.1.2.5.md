5.1.2.5 (L2) Ensure the option to remain signed in is hidden

After a successful sign-in, Microsoft Entra ID can ask **Stay signed in?** When the user agrees, a persistent refresh token is created that lasts 90 days by default and does not prompt for sign-in or MFA again. On a shared or public computer, the next person to open the browser gets the account and its cloud data.

The test reads `isKeepMeSignedInDisabled` from the default company branding and passes when it is `true`. A tenant without a default branding object never changed the setting and gets the default, which shows the option, so it fails. The property is not documented on the organizationalBranding resource.

#### Impact

Users are no longer asked to stay signed in, so they may have to sign in more often. Some SharePoint Online and Office 2010 features depend on a persistent sign-in and may show extra prompts.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com).
2. Go to **Entra ID** > **Users** > **User settings**.
3. Set **Show keep user signed in** to **No** and select **Save**.

#### Related links

* [Manage the 'Stay signed in?' prompt](https://learn.microsoft.com/entra/fundamentals/how-to-manage-stay-signed-in-prompt)
* [Reauthentication prompts and session lifetime](https://learn.microsoft.com/entra/identity/authentication/concepts-azure-multi-factor-authentication-prompts-session-lifetime)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.2.5](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
