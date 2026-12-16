function Test-MtCisGitHubRepositoryDeletionLimited {
    <#
    .SYNOPSIS
    CIS.GH.1.2.3: Ensure repository deletion is limited to specific users.

    .DESCRIPTION
    CIS GitHub Benchmark v1.2.0 section 1.2.3 marks this recommendation as Manual.
    When members can delete repositorys, repository administrators hold the permission and
    the result is Investigate. When only organization owners can delete them, the test
    checks the owners against GitHubApprovedOrganizationOwners and
    GitHubMaximumOrganizationOwners, each only when it is set. With neither set, the
    result is Investigate.

    .PARAMETER ApprovedOwners
    Logins or numeric user IDs of the organization owners approved as trusted and qualified.

    .PARAMETER MaximumOwners
    The most organization owners allowed. 0 does not check the count.

    .EXAMPLE
    Test-MtCisGitHubRepositoryDeletionLimited

    Returns Investigate when no approved owners or maximum are configured.

    .EXAMPLE
    Test-MtCisGitHubRepositoryDeletionLimited -ApprovedOwners 'octocat', 'hubot' -MaximumOwners 3

    Fails when an owner is not in the list or there are more than three owners.

    .LINK
    https://maester.dev/docs/commands/Test-MtCisGitHubRepositoryDeletionLimited
    #>
    [MaesterTest(
        Id = 'CIS.GH.1.2.3',
        Title = 'Ensure repository deletion is limited to specific users',
        Product = 'github',
        Feature = 'organization-settings',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1485', 'T1070'),
        Control = ('cis-github:1.2.3', 'nist-800-53-r5:AC-6'),
        Service = 'GitHub',
        Author = 'thetechgy'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [MaesterParameter(Setting = 'GitHubApprovedOrganizationOwners')]
        [string[]] $ApprovedOwners = @(),

        [MaesterParameter(Setting = 'GitHubMaximumOrganizationOwners')]
        [int] $MaximumOwners = 0
    )

    return Test-MtCisGitHubDeletionAccess -Kind Repository -ApprovedOwners $ApprovedOwners -MaximumOwners $MaximumOwners
}
