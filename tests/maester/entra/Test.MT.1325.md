An enabled Microsoft Entra Connect Sync user account can retain directory synchronization privileges after a migration. The password that Connect creates for this account doesn't expire. Use an application with a certificate for synchronization and remove obsolete access.

Microsoft requires **Microsoft Entra Connect Sync 2.6.84.0 or later and application-based authentication by April 7, 2027**. Synchronization can stop even if a server uses an application but runs an older version. Maester cannot see the installed version or confirm which credential a server uses.

Maester checks the users in the **Directory Synchronization Accounts** and **On Premises Directory Sync Account** roles. An enabled account fails the check even if it hasn't signed in recently. The report lists disabled accounts for cleanup. It treats the exact account name `ADToAADSyncServiceAccount` as Cloud Sync and ignores service principals.

A successful sign-in in the last seven days suggests that a server may still use the account. An older success can indicate a leftover account. Failed attempts don't count. Microsoft Graph needs Microsoft Entra ID P1 or P2 and permission to read sign-in activity to return a successful sign-in date. This history starts on December 1, 2023. A missing date doesn't prove inactivity.

#### Remediation action

1. On **each** Connect Sync server, including staging servers, verify the installed version and run `Get-ADSyncEntraConnectorCredential` in the ADSync PowerShell module. Check whether `ConnectorIdentityType` is `ServiceAccount` or `Application`. Treat the server name in the user principal name as a hint. Cloned servers can share an account.
2. Upgrade any outdated server. Starting with version 2.6.84.0, background synchronization no longer switches existing servers to application authentication. On servers still using `ServiceAccount`, open the Microsoft Entra Connect wizard, select **Additional tasks** > **Configure application-based authentication to Microsoft Entra ID** and follow the prompts.
3. Run `Get-ADSyncEntraConnectorCredential` again. Verify that `ConnectorIdentityType` is `Application` and that synchronization works as expected for each server's staging mode.
4. Only after confirming that no server needs the old account, [remove the legacy service account](https://learn.microsoft.com/entra/identity/hybrid/connect/authenticate-application-id#remove-a-legacy-service-account). If you must keep a custom account, remove its synchronization role and unnecessary privileges.

#### Related links

- [Microsoft Entra Connect Sync upgrade requirements](https://learn.microsoft.com/entra/identity/hybrid/connect/harden-update-ad-fs-pingfederate)
- [Application-based authentication](https://learn.microsoft.com/entra/identity/hybrid/connect/authenticate-application-id)
- [Connect Sync version history](https://learn.microsoft.com/entra/identity/hybrid/connect/reference-connect-version-history#26840)
- [Connect Sync accounts and permissions](https://learn.microsoft.com/entra/identity/hybrid/connect/reference-connect-accounts-permissions)
- [Troubleshoot application authentication on cloned servers](https://learn.microsoft.com/entra/identity/hybrid/troubleshoot-connect-sync-application-authentication)
- [Microsoft Graph sign-in activity](https://learn.microsoft.com/graph/api/resources/signinactivity?view=graph-rest-1.0#properties)

<!--- Results --->
%TestResult%
