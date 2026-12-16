1.2.1 (L2) Ensure that only organizationally managed/approved public groups exist

Microsoft 365 Groups is the foundational membership service that drives all teamwork across Microsoft 365. With Microsoft 365 Groups, you can give a group of people access to a collection of shared resources. When a new group is created in the
Administration panel, the default privacy value of the group is "Public". (In this case, ‘public’ means accessible to the identities within the organization without requiring group owner authorization to join.)
Ensure that Microsoft 365 Groups are set to **Private** in the Administration panel.

>Note: Although there are several different group types, this recommendation concerns Microsoft 365 Groups specifically.

#### Rationale

If group privacy is not controlled, any user may access sensitive information, depending on the group they try to access.
When the privacy value of a group is set to "Public," users may access data related to this group (e.g. SharePoint) via three methods:

1. The Azure Portal: Users can add themselves to the public group via the Azure Portal; however, administrators are notified when users access the Portal.
2. Access Requests: Users can request to join the group via the Groups application in the Access Panel. This provides the user with immediate access to the group, even though they are required to send a message to the group owner when
requesting to join.
3. SharePoint URL: Users can directly access a group via its SharePoint URL, which is usually guessable and can be found in the Groups application within the Access Panel.

#### Impact

If the recommendation is applied, group owners could receive more access requests than usual, especially regarding groups originally meant to be public.

#### How this test works

The test reads every Microsoft 365 group and fails on each public one. A public group whose object ID is listed in the `ApprovedGroups` test parameter is shown as approved and does not fail the check. Any other public group still fails it.

The parameter is empty by default, so without it every public group fails. To record the public groups the organization has approved, add their object IDs to `maester-config.json`:

```json
{
  "TestSettings": [
    {
      "Id": "CIS.M365.1.2.1",
      "Parameters": {
        "ApprovedGroups": [
          "00000000-0000-0000-0000-000000000001"
        ]
      }
    }
  ]
}
```

An entry can also be an object, `{ "Id": "...", "DisplayName": "..." }`, so the file can name the group; the test uses only the ID. An ID that matches no public Microsoft 365 group is named in the result, so an exception for a group that was deleted or made private does not go unnoticed. The parameter records approved exceptions; it does not change any group's privacy.

#### Remediation action

To enable only organizationally managed/approved public groups exist:

1. Navigate to Microsoft 365 admin center [https://admin.microsoft.com](https://admin.microsoft.com).
2. Click to expand **Teams & groups** select **Active teams & groups**.
3. If the organization has approved the group as public, leave it public and add its object ID to `ApprovedGroups` in `maester-config.json`; otherwise, on the **Active teams and groups** page, select the group's name that is public.
4. On the popup groups name page, **Select Settings**.
5. Under Privacy, select **Private**.

>Note: This check only evaluates Microsoft 365 (unified) groups, matching the CIS audit procedure (`groupTypes/any(c:c eq 'Unified')`).

#### Related links

* [Microsoft 365 Admin Center](https://admin.microsoft.com)
* [Set up self-service group management in Microsoft Entra ID](https://learn.microsoft.com/entra/identity/users/groups-self-service-management)
* [Compare types of groups in Microsoft 365](https://learn.microsoft.com/microsoft-365/admin/create-groups/compare-groups?view=o365-worldwide)
* [CIS Microsoft 365 Foundations Benchmark v7.0.0 - Page 39](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
