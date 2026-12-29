Checks for gaps in Conditional Access policies, by looking for excluded objects which are not specifically included
in another Conditional Access policy. Instead of looking at the historical sign-ins to find gaps, we try to spot possibly
overlooked exclusions which do not have a fallback.

The check compares excluded and included users, groups, roles, guest and external user types, applications, service
principals, agent identities, agent users, locations and platforms across all enabled policies. An object counts as
having a fallback only when an enabled policy includes it by its ID (or, for platforms and special values such as
`GuestsOrExternalUsers`, by the same value): an include of `All` does not count. A guest or external user type needs
another enabled policy that includes the same type, for all external tenants or for each listed tenant it is excluded
for, and does not exclude it as well. Policies that together cover all external tenants count too. An include of
`GuestsOrExternalUsers` counts as every type for all external tenants.

Filters, such as the filter for devices or a filter on custom security attributes, are not checked: a filter is a rule,
not an ID or value that another policy can include.

Three kinds of exclusion need no fallback and are skipped:

* An exclusion from a policy that blocks access. It is how a block policy allows the excluded objects, for example
  a policy that blocks Linux and macOS except for an allowed group.
* The emergency access accounts and groups configured in the `EmergencyAccessAccounts` setting, which are meant to be
  excluded from Conditional Access.
* The Directory Synchronization Accounts role, which Microsoft's
  [Conditional Access steps](https://learn.microsoft.com/entra/identity/conditional-access/policy-all-users-mfa-strength#create-a-conditional-access-policy)
  say to exclude when you use Microsoft Entra Connect or Microsoft Entra Connect Cloud Sync.

#### Remediation action

For each object listed, include it by its ID (for a guest or external user type, the same type and tenants) in another
enabled policy that protects it, or remove the exclusion.
If it is an emergency access account or group, add it to the `EmergencyAccessAccounts` setting in your Maester configuration.

<!--- Results --->
%TestResult%
