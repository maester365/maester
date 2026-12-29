Ensure that privileged Azure roles are not assigned at the root scope.

Assignments at the root scope (`/`) apply to every management group and subscription in the tenant. This check looks for the Contributor, Owner, Reservations Administrator, Role Based Access Control Administrator and User Access Administrator roles. These roles grant broad resource management or access management rights.

The check evaluates active role assignments. It does not evaluate eligible assignments in Privileged Identity Management.

[MT.1056](https://maester.dev/docs/tests/MT.1056) checks User Access Administrator on its own, so such an assignment fails both tests.

#### Remediation action

Assignments at the root scope can't be removed on the Access control (IAM) page of a management group. Remove them with the Azure CLI, as a Global Administrator:

1. In [Microsoft Entra ID](https://entra.microsoft.com), open **Properties** and set **Access management for Azure resources** to **Yes**.
2. Sign in again with `az login`, then list the assignments at the root scope:

    ```powershell
    az role assignment list --scope "/" --output table
    ```

3. Remove each privileged assignment that the list shows. Assign the role at a narrower scope first if it is still needed.

    ```powershell
    az role assignment delete --role "Owner" --assignee adminname@yourdomain.com --scope "/"
    ```

4. Set **Access management for Azure resources** back to **No**. This removes your own User Access Administrator assignment at the root scope.

#### Related links

* [Elevate access to manage all Azure subscriptions and management groups](https://learn.microsoft.com/azure/role-based-access-control/elevate-access-global-admin)
* [Azure built-in roles for privileged access](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/privileged)

<!--- Results --->
%TestResult%
