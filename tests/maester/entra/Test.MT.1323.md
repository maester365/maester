An unregistered device has no directory record. For this check, its `isCompliant` value is `False` and its other device properties are empty. The operating system reported by a browser does not fill in `device.operatingSystem` in a device filter.

A policy that requires multifactor authentication (MFA) and **excludes** `device.deviceOwnership -ne "Personal"` also exempts an unregistered device. Its ownership is empty, so it matches the exclusion. An unquoted `null` tests for an empty value. The string `"null"` is text.

Maester evaluates device filters on enabled Conditional Access policies and effective plan rules, including blocks. When an exclusion matches, it looks for another enabled policy covering the same users and resources without further sign-in conditions. That policy must block access or require MFA, an authentication strength, a compliant device, or a Microsoft Entra hybrid joined device. It can require a different control from the one skipped.

When another policy provides coverage, Maester names it in the result. Review additional exclusions, session-only policies and rules Maester cannot interpret. The comparison uses explicit assignments. It recognizes Exchange Online and SharePoint Online as part of Office 365. Otherwise, it compares resource IDs directly. It does not expand group membership or combine narrower policies. Configure emergency access users and groups by object ID in `EmergencyAccessAccounts` to disregard those extra exclusions without a directory lookup.

#### Remediation action

1. In the [Microsoft Entra admin center](https://entra.microsoft.com), go to **Entra ID** > **Conditional Access** > **Policies**. Open the policy in the result and review **Conditions** > **Filter for devices**.
2. To exempt known devices, use **Exclude** with a positive match, such as `device.extensionAttribute2 -eq "TeamsPhoneDevice"` for a policy that blocks access from other devices. Using `-ne` here reverses the exception.
3. To target only those known devices, use **Include** with the same positive match. An unregistered device then falls outside the intended scope. This check accepts that behavior.
4. Test with a pilot in report-only mode before enforcing the change. Compare the sign-in logs for a matching device, another registered device and an unregistered device. Verify emergency access separately.

#### Related links

- [Filters for devices in Conditional Access](https://learn.microsoft.com/entra/identity/conditional-access/concept-condition-filters-for-devices)
- [Manage persistent browser sessions](https://learn.microsoft.com/entra/identity/conditional-access/policy-all-users-persistent-browser)

<!--- Results --->
%TestResult%
