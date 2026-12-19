This test identifies Microsoft Entra ID Governance access package assignment policies with approval workflows that reference invalid approvers. Invalid approvers cause approval workflow failures, access request timeouts, and create significant operational overhead.

The test validates:
- User approvers exist in the directory and accounts are enabled
- Group approvers have at least one direct user member with an enabled account
- Policies requiring approval have approval stages with primary approvers configured

A group qualifies when at least one direct user has an enabled account. If other members cannot be verified, the report notes this without changing the group's result. The check does not expand nested groups.

An empty group or a group with neither users nor nested groups fails the check. If all direct users are disabled and there are no nested groups, the check also fails.

- **Investigate** means an approver type is unknown or member details are insufficient to decide. If a group contains a nested group and has no enabled direct users, verify whether members of the nested group can approve requests. This includes groups whose direct users are all disabled.
- **Skipped** means no policy requires approval or Graph denied access (HTTP 401 or 403).
- **Error** means a request failed or Graph returned malformed data, such as a missing ID or a non-Boolean approval flag.

A confirmed failure takes precedence over a later read error or denied access. The report lists any incomplete checks alongside the finding.

**Note:** Manager approvers are noted but not validated (resolved at request time).

## Remediation action

**For Deleted User Approvers:**
1. Navigate to [Entra Admin Center → Identity Governance → Access Packages](https://entra.microsoft.com/#view/Microsoft_AAD_ELM/Dashboard.ReactView)
2. Select the affected access package → **Policies** tab
3. Edit the affected policy → **Approval** settings
4. Remove deleted users and add valid replacement approvers
5. Consider using groups for resilience
6. Test the approval workflow

**For Disabled User Approvers:**
1. Determine if user should be re-enabled or replaced
2. If temporary: Re-enable the user account in Entra ID
3. If permanent: Replace with active user or group
4. Update policy **Approval** settings

**For Deleted or Missing Groups:**
1. Edit the policy → **Approval** settings
2. Remove references to deleted groups
3. Create or select a valid approval group with active members
4. Update the policy and save

**For Approval Groups Without Enabled Users:**
1. Navigate to [Entra ID → Groups](https://entra.microsoft.com/#view/Microsoft_AAD_IAM/GroupsManagementMenuBlade)
2. Add an appropriate user with an enabled account to the approval group
3. Ensure multiple members for redundancy
4. Verify the access package policy

**For Missing Approval Stages or Primary Approvers:**
1. Edit the policy → **Approval** settings
2. Add at least one approval stage
3. Configure primary approvers (users, groups, or manager)
4. Set timeout values and save

## Related links

- [Microsoft Entra ID Governance Documentation](https://learn.microsoft.com/entra/id-governance/)
- [Configure Access Package Approval](https://learn.microsoft.com/entra/id-governance/entitlement-management-access-package-approval-policy)
- [Approval Workflow Settings](https://learn.microsoft.com/entra/id-governance/entitlement-management-access-package-request-policy)
- [Microsoft Graph API - Approval Settings](https://learn.microsoft.com/graph/api/resources/approval)

<!--- Results --->
%TestResult%
