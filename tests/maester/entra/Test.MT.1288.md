Guest users should sign in with their own identity, not with credentials your organization holds for them.

A local guest is a guest account that signs in with a password your organization holds: one set in Microsoft Entra ID, or an account synced from Active Directory. Microsoft recommends against issuing local credentials to external users. These sign-ins never reach the partner's identity provider, so the partner's MFA, sign-in policies and offboarding don't apply to them. When the person leaves the partner organization, the account in your tenant keeps working until someone here notices and disables it.

A guest who signs in with their own identity through B2B collaboration has a federated identity: another Microsoft Entra organization (ExternalAzureAD), a Microsoft account, Google, Facebook, email one-time passcode or a SAML/WS-Fed identity provider. This check lists the enabled guests whose identities show only your tenant's own sign-in name. Disabled local guests are listed but don't fail the check. Pending invitations are left out, because a guest's identity is set only when the invitation is redeemed.

#### Remediation action

Convert each local guest to B2B collaboration by inviting the existing account. The account keeps its object ID, user principal name, group memberships and app assignments.

1. Get the address of the guest's own account from the guest or their sponsor.
2. In **Entra ID**, navigate to **Users** > **[All users](https://entra.microsoft.com/#view/Microsoft_AAD_UsersAndTenants/UserManagementMenuBlade/~/AllUsers)** and open the guest.
3. Set the **Email** property to that address.
4. On the **Overview** tab, select **Convert to external user**, enter the address and select **Send**.
5. Once the guest has accepted the invitation and signs in with their own account, reset the local password to a random value. Until then both credentials work, and this check can't tell whether the old password was reset. For a guest synced from Active Directory, set the password of the on-premises account to a random value instead.

Microsoft Entra Connect Sync writes `onPremisesUserPrincipalName` by default, and the conversion is blocked for an account that has it: change the sync rule first. Stop creating local accounts for external users and invite them instead.

#### Related links

* [Convert local guest accounts to Microsoft Entra B2B guest accounts](https://learn.microsoft.com/entra/architecture/10-secure-local-guest)
* [Invite internal users to B2B collaboration](https://learn.microsoft.com/entra/external-id/invite-internal-users)
* [Properties of B2B guest users: Identities](https://learn.microsoft.com/entra/external-id/user-properties#identities)

<!--- Results --->
%TestResult%
