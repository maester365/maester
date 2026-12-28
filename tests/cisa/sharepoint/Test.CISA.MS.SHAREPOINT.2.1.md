File and folder default sharing scope SHALL be set to Specific People (only the people the user specifies).

Rationale: Overly permissive default sharing settings increase the risk of unintentional data exposure. Setting the default to Specific People ensures users make deliberate sharing decisions.

#### What this check evaluates

Following ScubaGear MS.SHAREPOINT.2.1v1, this check passes when `DefaultSharingLinkType` is `Direct`. It fails for `Internal`, `AnonymousAccess`, or `None`. A denied read skips the check. A missing or unrecognized value produces an error.

SharePoint and OneDrive can each use a different default link. The result highlights differences in `CoreDefaultShareLinkScope` and `OneDriveDefaultShareLinkScope` without changing the verdict. If `CoreDefaultLinkToExistingAccess` or `OneDriveDefaultLinkToExistingAccess` is enabled, that service defaults to a link for people who already have access. This link grants no new permissions.

A passing result alone cannot tell you which link a user sees. Review both services when their settings differ or are unavailable.

#### Remediation action:

1. Sign in to the [SharePoint admin center](https://go.microsoft.com/fwlink/?linkid=2185219).
2. Select Policies > Sharing.
3. Under File and folder links, set the default link type to **Specific people (only the people the user specifies)**.
4. Select Save.

#### Related links

* [CISA 2 Default Sharing Scope - MS.SHAREPOINT.2.1v1](https://github.com/cisagov/ScubaGear/blob/main/PowerShell/ScubaGear/baselines/sharepoint.md#mssharepoint21v1)
* [CISA ScubaGear Rego Reference](https://github.com/cisagov/ScubaGear/blob/main/PowerShell/ScubaGear/Rego/SharepointConfig.rego)
* [SharePoint and OneDrive default link settings](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant#-coredefaultsharelinkscope)

<!--- Results --->
%TestResult%
