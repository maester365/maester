This test checks the primary approvers in each required stage of a Microsoft Entra ID Governance access package assignment policy.

An enabled user listed individually or as a member of a primary approver group, directly or through a nested group, is sufficient for that stage. Members of nested groups can approve requests, so a group whose direct members don't include an enabled user is checked for one at any depth. Other groups in the same stage are still checked. The report notes any groups that Graph could not read. A valid approver in one stage cannot satisfy another stage.

The test checks each page of group members and stops reading that group as soon as it finds an enabled direct user. Each page must contain a list of members. An incomplete list cannot establish that the group lacks enabled users. The test always requests all pages of access packages and assignment policies.

Managers and sponsors are resolved for each request. When a stage relies only on these approvers, the report lists the stage and its approver types as **not evaluated**. That stage does not affect the verdict. If the same stage also lists users or groups, the test evaluates those users and groups.

If the test cannot confirm an enabled approver, an empty group, a group with no user members, or a group whose users are all disabled, including the users of its nested groups, fails the stage. A denied lookup in the same stage does not hide a confirmed failure, regardless of the order of the groups.

- **Investigate** means an approver type is unknown or member details are insufficient to decide.
- **Skipped** with reason code `NotApplicable` means no policy requires approval or all stages rely only on managers or sponsors. The report explains which condition applies.
- **Skipped** also applies when access denials (HTTP 401 or 403) or failures on subsequent member pages prevent a verdict. The report identifies the affected groups.
- **Error** means another request failed or Graph returned malformed data, such as a missing ID or a non-Boolean approval flag.

A confirmed stage failure takes precedence over incomplete checks in other stages. The report lists incomplete checks alongside the finding.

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
