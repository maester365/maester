5.1.5.7 (L2) Ensure workload identities are not permanently assigned privileged roles

Service principals, managed identities and agent identities sign in without a person and without MFA. When one of them holds a privileged role such as Global Administrator or Privileged Role Administrator permanently, anyone who obtains its credential, or controls the code that runs as it, has that privilege at any time.

The recommended state is that no workload identity holds a privileged role (custom or built-in, as Microsoft Entra marks them) without an end time, and that no group holding a privileged role has a workload identity as a member. With Microsoft Entra ID P2 or Governance, give workload identities time-bound assignments through Privileged Identity Management. Without those licences assignments cannot be time-bound, so every privileged role assignment to a workload identity fails; grant a narrower role, or Microsoft Graph application permissions, instead.

Members of role-assigned groups are read through the beta endpoint, because the v1.0 list of group members does not return service principals. When a group's members cannot be read, the result asks for investigation.

Maester's [MT.1027](https://maester.dev/docs/tests/MT.1027) looks at a related question (service principals with a client secret and a permanent Control Plane role) and scopes by the Enterprise Access Model, so it does not answer this recommendation.

#### Remediation action

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com) and go to **Entra ID** > **Roles & admins** > **All roles**, filtered to **Privileged** roles.
2. For each service principal that the result lists, remove the active assignment, or (with Privileged Identity Management) replace it with a time-bound active assignment that has an end date.
3. For each role-assigned group the result lists, remove the service principals and agent identities from the group.

#### Related links

* [Microsoft Entra built-in roles: privileged roles and permissions](https://learn.microsoft.com/entra/identity/role-based-access-control/privileged-roles-permissions)
* [Assign Microsoft Entra roles in Privileged Identity Management](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-how-to-add-role-to-user)
* [Securing workload identities](https://learn.microsoft.com/entra/workload-id/workload-identities-overview)
* [CIS Microsoft 365 Foundations Benchmark v8.0.0 - 5.1.5.7](https://www.cisecurity.org/benchmark/microsoft_365)

<!--- Results --->
%TestResult%
