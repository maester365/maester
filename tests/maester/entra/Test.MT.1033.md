Checks if the Conditional Access Policies for blocking legacy authentication is active and used.

Maester evaluates up to five member users with the Conditional Access What If API and creates one result per user (MT.1033.&lt;n&gt;). Emergency access accounts are excluded: the accounts and groups (including their members) listed in `GlobalSettings.EmergencyAccessAccounts` in `maester-config.json`.
Override the `EmergencyAccessAccounts` parameter in this test's `TestSettings` row to use a different list.

See [Block legacy authentication - Microsoft Learn](https://learn.microsoft.com/entra/identity/conditional-access/howto-conditional-access-policy-block-legacy)

#### Remediation action

Create a Conditional Access policy that blocks legacy authentication for all users, excluding your emergency access accounts.

<!--- Results --->
%TestResult%
