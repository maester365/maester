A Conditional Access policy with application-enforced restrictions can help minimize the risk of data leakage from a shared device.

Learn more:
https://aka.ms/CATemplatesAppRestrictions

#### Configuration parameters

If your tenant already enforces a baseline Conditional Access policy requiring a compliant device for all users (with no role or guest exclusions, and any excluded users or groups matching the accounts/groups configured in `EmergencyAccessAccounts`) and Office 365 (or all apps, with no SharePoint/Exchange exclusions or application filter) across all platforms, all locations, and all client app types — without risk, device-filter, or authentication-flow narrowing — you can allow `MT.1019` to pass on that baseline in `maester-config.json`:

```json
{
  "TestSettings": [
    {
      "Id": "MT.1019",
      "Parameters": {
        "AcceptCompliantDeviceBaseline": true
      }
    }
  ]
}
```

#### Remediation action

Review the configuration described above.

<!--- Results --->
%TestResult%
