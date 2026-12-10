Exclude emergency access (break-glass) accounts or groups from Conditional Access policies that could block emergency sign-in.

MT.1005 accepts an exclusion or an explicit inclusion of the emergency access user or group. A policy that explicitly targets those accounts can therefore pass without excluding them, unless it uses the Block grant control. A Block policy must exclude them. Without a configured account or group, Maester detects the emergency access user or group from policy exclusions.

See [Manage emergency access accounts in Microsoft Entra ID - Microsoft Learn](https://learn.microsoft.com/entra/identity/role-based-access-control/security-emergency-access)

<!--- Results --->
%TestResult%
