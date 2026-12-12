Exclude emergency access (break-glass) accounts or groups from Conditional Access policies that could block emergency sign-in.

MT.1005 accepts an exclusion of the emergency access user or group, or an explicit inclusion in a dedicated policy: one that targets only the emergency access accounts and groups (no other users, groups, roles or guests) and requires only MFA or an authentication strength. Any other policy, such as one that also targets an admins group or requires a compliant device, an approved app, token protection or Block, must exclude them. Without a configured account or group, Maester detects the emergency access user or group from policy exclusions.

See [Manage emergency access accounts in Microsoft Entra ID - Microsoft Learn](https://learn.microsoft.com/entra/identity/role-based-access-control/security-emergency-access)

<!--- Results --->
%TestResult%
