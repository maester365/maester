1.2.3 (L1) Ensure repository deletion is limited to specific users

CIS Benchmark: CIS GitHub Benchmark v1.2.0

Assessment Status: Manual

#### Rationale

Deleting repositories can cause major source loss, break delivery workflows, and hide malicious or accidental activity. Repository deletion should therefore be limited to a small set of trusted people whose access is reviewed intentionally.

#### Impact

Members without the required repository or organization role will not be able to delete or transfer repositories. Teams may need a documented owner-led process for repository retirement.

#### Maester automation note

CIS marks this recommendation as Manual. Maester reads the organization setting that maps to CIS GH 1.2.3:

- When `members_can_delete_repositories` is `true`, repository administrators can delete repositories. CIS requires verifying that they are trusted and qualified, so the test reports **Investigate**.
- When it is `false`, only organization owners can delete repositories. CIS still requires verifying that the owners are trusted and qualified. Set either or both of these test parameters, in a `TestSettings` row for `CIS.GH.1.2.3`, to have Maester check the owners:
  - `ApprovedOwners`: the logins or numeric user IDs of the owners you have approved. The test fails if any other user is an owner.
  - `MaximumOwners`: the most owners you allow. The test fails if there are more. CIS gives no number, so there is no default.

  The test passes when every setting you configured is met. With neither set, it reports **Investigate**, as it does when members can delete repositories.

See [GitHub CIS configuration](https://maester.dev/docs/next/configuration/github-cis) for an example.

#### API evidence

- `GET /orgs/{org}`: the `members_can_delete_repositories` field.
- `GET /orgs/{org}/members?role=admin`: the organization owners, read only when owners alone can delete repositories and an approved list or maximum is configured. If the complete list cannot be read, the test is **Skipped** with the reason.

#### Permissions required

GitHub requires organization-owner visibility for full organization details. Use `Connect-MtGitHub` with a classic PAT that has `admin:org`, or a fine-grained PAT with organization Members read and Administration read permissions.

#### Remediation summary

In the organization settings, open **Member privileges** and disable the option that allows members to delete or transfer repositories for the organization. If the setting remains enabled, manually verify that repository administrators are limited to trusted users and document the review. If the setting is disabled, verify that organization owners are limited to trusted users and document the review.

#### Known limitations

The test does not list repository administrators. When members can delete repositories, review the administrators of each repository yourself. The approved owner list records your review; the test does not judge whether a user is trusted.

#### Related links

* [CIS GitHub Benchmark v1.2.0 - Section 1.2.3](https://www.cisecurity.org/benchmark/github)
* [GitHub REST API: Get an organization](https://docs.github.com/en/rest/orgs/orgs#get-an-organization)
* [GitHub REST API: List organization members](https://docs.github.com/en/rest/orgs/members#list-organization-members)

<!--- Results --->
%TestResult%
