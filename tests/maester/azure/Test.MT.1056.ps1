function Test-MtUserAccessAdmin {
    <#
    .SYNOPSIS
    Checks whether privileged Azure roles are assigned at the root scope

    .DESCRIPTION
    Checks for root-scope assignments of Contributor, Owner, Reservations Administrator,
    Role Based Access Control Administrator, and User Access Administrator.

    .EXAMPLE
    Test-MtUserAccessAdmin

    Returns true if none of the checked privileged roles are assigned at the root scope

    .LINK
    https://maester.dev/docs/commands/Test-MtUserAccessAdmin
    #>
    [MaesterTest(
        Id = 'MT.1056',
        Title = 'Ensure privileged Azure roles are not assigned at the root scope',
        Product = 'azure',
        RelatedProduct = 'entra',
        Feature = 'access-management',
        Area = 'privileged-access',
        ResourceType = 'User',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1078.004', 'T1098.003'),
        Control = ('nist-800-53-r5:AC-6(5)', 'nist-800-53-r5:AC-2'),
        Service = ('Azure', 'Graph'),
        Author = 'Oppedijk',
        Contributor = 'merill'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose "Checking if connected to Graph"
    Write-Verbose "Getting privileged Azure role assignments at the root scope"

    $userAccessResult = Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' -Filter 'atScope()' -ApiVersion '2022-04-01'

    if ($null -eq $userAccessResult) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    $privilegedRoleDefinitionIds = @(
        'b24988ac-6180-42a0-ab88-20f7382dd24c' # Contributor
        '8e3af657-a8ff-443c-a75c-2fe8c4bcb635' # Owner
        'a8889054-8d42-49c9-bc1c-52486c10e7cd' # Reservations Administrator
        'f58310d9-a9f6-439a-9e8d-f62e7b41a168' # Role Based Access Control Administrator
        '18d7d88d-d35e-4fb5-a5c3-7773c20a72d9' # User Access Administrator
    )
    $privilegedRoleAssignments = @(
        Get-ObjectProperty $userAccessResult 'value' |
        Where-Object {
            $properties = Get-ObjectProperty $_ 'properties'
            $roleDefinitionId = if ($null -ne $properties) {
                Get-ObjectProperty $properties 'roleDefinitionId'
            } else {
                Get-ObjectProperty $_ 'roleDefinitionId'
            }
            ([string]$roleDefinitionId).Split('/')[-1] -in $privilegedRoleDefinitionIds
        }
    )

    # Get the count of role assignments
    $roleAssignmentCount = $privilegedRoleAssignments | Measure-Object | Select-Object -ExpandProperty Count

    $testResult = $roleAssignmentCount -eq 0

    if ($testResult) {
        $testResultMarkdown = "Well done. None of the checked privileged Azure roles are assigned at the root scope."
    } else {
        $testResultMarkdown = "Your tenant has $roleAssignmentCount assignment(s) to privileged Azure roles at the root scope. The check includes Contributor, Owner, Reservations Administrator, Role Based Access Control Administrator, and User Access Administrator.`n`n"

        $testResultMarkdown += Get-MtDirectoryObjects $privilegedRoleAssignments.properties.principalId -AsMarkdown
    }

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult

}
