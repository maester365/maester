function Get-MtAzureRoleAssignmentData {
    <#
    .SYNOPSIS
    Reads active, eligible or policy assignments made at an exact Azure scope.

    .DESCRIPTION
    Throws System.UnauthorizedAccessException when the account may not read the scope, so callers can
    tell a missing permission from any other failure.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Scope,

        [Parameter(Mandatory)]
        [ValidateSet('roleAssignments', 'roleEligibilityScheduleInstances', 'roleManagementPolicyAssignments')]
        [string] $Collection,

        # Includes assignments at Azure root scope when the requested scope is its tenant root management group.
        [switch] $IncludeInheritedRoot
    )

    $request = @{
        RelativeUri = "$Scope/providers/Microsoft.Authorization/$Collection"
        ApiVersion  = if ($Collection -eq 'roleAssignments') { '2022-04-01' } else { '2020-10-01' }
    }
    if ($Collection -ne 'roleManagementPolicyAssignments') {
        $request.Filter = 'atScope()'
    }

    $page = Invoke-MtAzureRequest @request -ErrorAction Stop
    # Invoke-MtAzureRequest returns nothing when Azure answers 401 or 403 on page 1,
    # and preserves nextLink on a partial result when Azure answers 401 or 403 on a later page.
    if ($null -eq $page -or ($page.nextLink -and -not [string]::IsNullOrWhiteSpace([string]$page.nextLink))) {
        throw [System.UnauthorizedAccessException]::new("The account cannot read Azure $Collection at $Scope.")
    }
    if ($page.error -or $page.value -isnot [System.Collections.IList]) {
        throw "Could not read Azure $Collection at $Scope."
    }
    foreach ($item in $page.value) {
        if (-not $item.properties.scope -or -not $item.properties.roleDefinitionId) {
            throw "Azure returned an incomplete $Collection entry."
        }
        if ($item.properties.scope -eq $Scope -or
            ($IncludeInheritedRoot -and $item.properties.scope -eq '/')) {
            $item.properties
        }
    }
}
