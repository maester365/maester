1.2.4 (L1) Ensure issue deletion is limited to specific users

CIS Benchmark: CIS GitHub Benchmark v1.2.0

Assessment Status: Manual

#### Rationale

Issues often capture defects, milestones, operational history, and security-relevant discussion. Broad issue deletion rights can disrupt development records or remove evidence of suspicious activity, so deletion should be limited to trusted users.

#### Impact

Members without the required repository or organization role will not be able to delete issues. Organizations may need a documented escalation path for legitimate issue cleanup.

#### Maester automation note

CIS marks this recommendation as Manual. Maester reads the organization setting that maps to CIS GH 1.2.4:

- When `members_can_delete_issues` is `true`, repository administrators can delete issues. CIS requires verifying that they are trusted and qualified, so the test reports **Investigate**.
- When it is `false`, only organization owners can delete issues. CIS still requires verifying that the owners are trusted and qualified. Set either or both of these test parameters, in a `TestSettings` row for `CIS.GH.1.2.4`, to have Maester check the owners:
  - `ApprovedOwners`: the logins or numeric user IDs of the owners you have approved. The test fails if any other user is an owner.
  - `MaximumOwners`: the most owners you allow. The test fails if there are more. CIS gives no number, so there is no default.

  The test passes when every setting you configured is met. With neither set, it reports **Investigate**, as it does when members can delete issues.

See [GitHub CIS configuration](https://maester.dev/docs/next/configuration/github-cis) for an example.

#### API evidence

- `GET /orgs/{org}`: the `members_can_delete_issues` field.
- `GET /orgs/{org}/members?role=admin`: the organization owners, read only when owners alone can delete issues and an approved list or maximum is configured. If the complete list cannot be read, the test is **Skipped** with the reason.

#### Permissions required

GitHub requires organization-owner visibility for full organization details. Use `Connect-MtGitHub` with a classic PAT that has `admin:org`, or a fine-grained PAT with organization Members read and Administration read permissions.

#### Remediation summary

In the organization settings, open **Member privileges** and disable the option that allows members to delete issues for the organization. If the setting remains enabled, manually verify that repository administrators are limited to trusted users and document the review. If the setting is disabled, verify that organization owners are limited to trusted users and document the review.

#### Known limitations

The test does not list repository administrators. When members can delete issues, review the administrators of each repository yourself. The approved owner list records your review; the test does not judge whether a user is trusted.

#### Related links

* [CIS GitHub Benchmark v1.2.0 - Section 1.2.4](https://www.cisecurity.org/benchmark/github)
* [GitHub REST API: Get an organization](https://docs.github.com/en/rest/orgs/orgs#get-an-organization)
* [GitHub REST API: List organization members](https://docs.github.com/en/rest/orgs/members#list-organization-members)

<!--- Results --->
%TestResult%
