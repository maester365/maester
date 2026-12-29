function Test-MtUserAccessAdmin {
    <#
    .SYNOPSIS
    Checks if any Global Admins have User Access Control permissions at the Root Scope

    .DESCRIPTION
    Ensure that no one has permanent access to all subscriptions through the Root Scope.

    .EXAMPLE
    Test-MtUserAccessAdmin

    Returns true if no User Access Control permissions are assigned at the root scope

    .LINK
    https://maester.dev/docs/commands/Test-MtUserAccessAdmin
    #>
    [MaesterTest(
        Id = 'MT.1056',
        Title = 'Ensure that no person has permanent access to all Azure subscriptions at the root scope',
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
    Write-Verbose "Getting all User Access Administrators at Root Scope"

    $userAccessResult = Invoke-MtAzureRequest -RelativeUri 'providers/Microsoft.Authorization/roleAssignments' -Filter 'atScope()' -ApiVersion '2022-04-01'

    if ($null -eq $userAccessResult) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    if ($userAccessResult.PSObject.Properties['nextLink'] -and -not [string]::IsNullOrWhiteSpace([string]$userAccessResult.nextLink)) {
        Add-MtTestResultDetail -SkippedBecause NotAuthorized
        return $null
    }

    # An empty list means no assignments. No list at all means we don't know.
    if ($userAccessResult.value -isnot [System.Collections.IList]) {
        throw 'Azure returned no list of role assignments at the root scope.'
    }

    $userAccessAdmins = @(
        $userAccessResult.value | Where-Object {
            $roleDefinitionId = [string]$_.properties.roleDefinitionId
            if ([string]::IsNullOrWhiteSpace($roleDefinitionId)) {
                throw 'An Azure root role assignment has no role definition ID.'
            }
            $roleDefinitionId -match '(^|/)18d7d88d-d35e-4fb5-a5c3-7773c20a72d9$'
        }
    )

    # Get the count of role assignments
    $roleAssignmentCount = $userAccessAdmins | Measure-Object | Select-Object -ExpandProperty Count

    $testResult = $roleAssignmentCount -eq 0

    if ($testResult) {
        $testResultMarkdown = "Well done. Your tenant has no User Access Administrators."
    } else {
        $testResultMarkdown = "Your tenant has $roleAssignmentCount resource(s) with access to manage access to all Azure subscriptions and management groups in this tenant.`n`n"

        $testResultMarkdown += Get-MtDirectoryObjects $userAccessAdmins.properties.principalId -AsMarkdown
    }

    Add-MtTestResultDetail -Result $testResultMarkdown
    return $testResult

}
