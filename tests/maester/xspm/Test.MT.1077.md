Especially, owners with lower privilege than the application should be removed from ownership.
Microsoft also mentions this [risk of elevation of privilege](https://learn.microsoft.com/entra/identity/enterprise-apps/overview-assign-app-owners) over what the owner has access to as a user.
Those delegations can be identified by the `Tier breach` flag in the test results.

But even owners with the same or higher privilege should not be delegated ownership because of missing support for just-in-time access (eligibility in PIM), enforced step-up authentication (authentication context by PIM in Entra ID roles), or assignment via group membership.

_Side Note: Currently, due to limitations of XSPM data, only assignments on application objects are identified._

### How to fix

Remove ownership and replace it (if necessary) by using [object-level role assignments](https://learn.microsoft.com/entra/identity/role-based-access-control/manage-roles-portal?tabs=admin-center#assign-roles-with-app-registration-scope), and avoid any lateral movement paths by delegating to administrators with lower privilege classification (tier breach).

Whoever gets this role can still act as the application, so they are effectively privileged too. [MT.1327](https://maester.dev/docs/tests/MT.1327) reports these assignments when the application has a high-risk Microsoft Graph application permission or a privileged Microsoft Entra role for the whole tenant, and explains how to reduce the risk.

<!--- Results --->
%TestResult%
