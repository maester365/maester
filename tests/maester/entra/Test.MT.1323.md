An unregistered device is one your tenant doesn't know. In a device filter, its `isCompliant` value is `False` and every other property is empty, even the operating system that the browser reports.

This makes some exclusions wider than they look. A policy that requires multifactor authentication (MFA) and **excludes** `device.deviceOwnership -ne "Personal"` seems to leave out company devices only. It also leaves out every unregistered device, because an empty value isn't `Personal`. Excluding `device.isCompliant -eq False` or `device.extensionAttribute1 -eq null` has the same effect.

Maester reads the filter of every enabled policy and plan rule, including policies that block. When an exclusion also matches an unregistered device, it looks for another enabled policy that covers the same users and resources and still blocks access or requires MFA, an authentication strength, a compliant device or a Microsoft Entra hybrid joined device.

* **Failed**: no other policy covers them.
* **Investigate**: the other policy leaves something out, such as accounts, applications or locations. Also when the policy only has session controls, or when Maester can't evaluate the filter or read the policy plans.
* **Passed**: another policy covers them, and the result names it. Also when no exclusion matches an unregistered device.

The comparison uses the assignments as they are written. It doesn't expand groups or combine several narrower policies. Exclusions for your [emergency access accounts](https://maester.dev/docs/configuration/emergency-access-accounts) and for the directory synchronization roles don't count, unless the policy with the filter targets them by name.

#### Remediation action

1. In the [Microsoft Entra admin center](https://entra.microsoft.com), go to **Entra ID** > **Conditional Access** > **Policies**. Open the policy in the result and review **Conditions** > **Filter for devices**.
2. To leave out devices you know, use **Exclude** with a rule that names them, such as `device.extensionAttribute2 -eq "TeamsPhoneDevice"`. With `-ne`, the policy does the opposite: it applies to those devices and leaves out all the others.
3. To target only devices you know, use **Include** with the same rule. Unregistered devices are then out of scope on purpose, and this check accepts it.
4. Test with a pilot in report-only mode before enforcing the change. Compare the sign-in logs for a matching device, another registered device and an unregistered device. Verify emergency access separately.

#### Related links

- [Filters for devices in Conditional Access](https://learn.microsoft.com/entra/identity/conditional-access/concept-condition-filters-for-devices)
- [Manage persistent browser sessions](https://learn.microsoft.com/entra/identity/conditional-access/policy-all-users-persistent-browser)

<!--- Results --->
%TestResult%
