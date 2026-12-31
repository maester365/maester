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

A filter, such as the filter for devices or a filter on custom security attributes, includes or excludes whatever
matches its rule, so there is no ID to compare. A filter that excludes counts as having a fallback only when another
enabled policy has the same kind of filter in include mode with the same rule text. The check reads the rule text only
and does not work out what a rule matches, so two rules that are written differently never count as the same. Every
other excluding filter is listed for review, and the result is Investigate when such filters are the only open item.

A filter can exclude objects on purpose, for example Teams phones or admin workstations. Once you have reviewed its
rule, add the rule to `ExcludedFilterRules` in `maester-config.json`, and the check skips it in every policy and every
kind of filter. The result lists each rule the way the config needs it, so copy it with its quotes:

```json
{
  "TestSettings": [
    {
      "Id": "MT.1036",
      "Parameters": {
        "ExcludedFilterRules": [
          "device.extensionAttribute2 -eq \"TeamsPhoneDevice\""
        ]
      }
    }
  ]
}
```

A rule is skipped only when it matches character by character. If it changes in the policy, it is listed again.

Device states, a condition Microsoft deprecated in favor of the filter for devices, are not checked.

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

For each filter listed, check that another enabled policy protects what its rule matches. The check confirms a fallback
only when an enabled policy has the same kind of filter in include mode with the same rule. A filter in include mode
limits its policy to what the rule matches, so add it to a policy meant for those objects only, not to a broader policy.
Or remove the excluding filter. If the exclusion is intended, add its rule to `ExcludedFilterRules`.

<!--- Results --->
%TestResult%
