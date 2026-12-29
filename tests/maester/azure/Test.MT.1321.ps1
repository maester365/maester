function Test-MtAzureRootPrivilegedRole {
    <#
    .SYNOPSIS
    Checks whether privileged Azure roles are assigned at the root scope

    .DESCRIPTION
    Checks for active root-scope (/) assignments of Contributor, Owner,
    Role Based Access Control Administrator and User Access Administrator. Assignments at this scope
    apply to every subscription and management group in the tenant.

    .EXAMPLE
    Test-MtAzureRootPrivilegedRole

    Returns true if none of the checked privileged roles are assigned at the root scope

    .LINK
    https://maester.dev/docs/tests/MT.1321
    #>
    [MaesterTest(
        Id = 'MT.1321',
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
        Author = 'Oppedijk'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose "Getting privileged Azure role assignments at the root scope"

    $result = Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' -Filter 'atScope()' -ApiVersion '2022-04-01'

    # Nothing means Azure refused the first page; a remaining nextLink means it refused a later one.
    if ($null -eq $result -or ($result.PSObject.Properties['nextLink'] -and -not [string]::IsNullOrWhiteSpace([string]$result.nextLink))) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    # An empty list means no assignments. No list at all means we don't know.
    if ($result.value -isnot [System.Collections.IList]) {
        throw 'Azure returned no list of role assignments at the root scope.'
    }

    $privilegedRoles = @{
        'b24988ac-6180-42a0-ab88-20f7382dd24c' = 'Contributor'
        '8e3af657-a8ff-443c-a75c-2fe8c4bcb635' = 'Owner'
        'f58310d9-a9f6-439a-9e8d-f62e7b41a168' = 'Role Based Access Control Administrator'
        '18d7d88d-d35e-4fb5-a5c3-7773c20a72d9' = 'User Access Administrator'
    }

    $privilegedAssignments = @(
        $result.value | Where-Object {
            $roleDefinitionId = [string]$_.properties.roleDefinitionId
            if ([string]::IsNullOrWhiteSpace($roleDefinitionId)) {
                throw 'An Azure root role assignment has no role definition ID.'
            }
            $privilegedRoles.ContainsKey($roleDefinitionId.Split('/')[-1])
        }
    )

    $testResult = $privilegedAssignments.Count -eq 0

    if ($testResult) {
        $testResultMarkdown = "Well done. None of the checked privileged Azure roles are assigned at the root scope."
    } else {
        $testResultMarkdown = "Your tenant has $($privilegedAssignments.Count) privileged Azure role assignment(s) at the root scope, held by:`n`n"

        # One line per assignment, because removing one needs both the principal and the role.
        foreach ($assignment in $privilegedAssignments.properties) {
            $principal = (Get-MtDirectoryObjects $assignment.principalId -AsMarkdown).TrimEnd()
            $testResultMarkdown += "$principal - $($privilegedRoles[$assignment.roleDefinitionId.Split('/')[-1]])`n"
        }
    }

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult
}
