Ensure that privileged Azure roles are not assigned at the root management group scope.

Assignments at the root scope apply across Azure subscriptions and management groups. This check looks for the Contributor, Owner, Reservations Administrator, Role Based Access Control Administrator, and User Access Administrator roles. These roles grant broad resource management or access-management capabilities and should not be assigned at the root scope.

The check evaluates active role assignments at the Root Scope; it does not evaluate eligible assignments in Privileged Identity Management.

#### Remediation action

To review and remove assignments at the tenant root management group:

1. In the [Azure portal](https://portal.azure.com), open **Management groups** and select the tenant root management group.
2. Select **Access control (IAM)** > **Role assignments**.
3. Review assignments for **Contributor**, **Owner**, **Reservations Administrator**, **Role Based Access Control Administrator**, and **User Access Administrator**.
4. Remove assignments that are not required at the root scope. Prefer a narrower scope or an eligible PIM assignment where appropriate.

Global Administrators who enabled access management for Azure resources can also review and remove their elevated User Access Administrator assignment in Microsoft Entra ID > **Properties** > **Access management for Azure resources**.

To check and remove the admins through CLI:
```sh
az role assignment list --scope "/" --all --output table

az role assignment delete --role "User Access Administrator" --assignee adminname@yourdomain.com --scope "/"
```

#### Related links

* [Azure built-in roles for privileged access](https://learn.microsoft.com/en-us/azure/role-based-access-control/built-in-roles/privileged)

<!--- Results --->
%TestResult%
