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
    # Invoke-MtAzureRequest returns nothing when Azure answers 401 or 403.
    if ($null -eq $page) {
        throw [System.UnauthorizedAccessException]::new("The account cannot read Azure $Collection at $Scope.")
    }
    $seen = [System.Collections.Generic.HashSet[string]]::new()
    while ($true) {
        if ($null -eq $page -or $page.error -or $page.value -isnot [System.Collections.IList]) {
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
        if (-not $page.nextLink) { break }
        if (-not $seen.Add($page.nextLink)) { throw "Azure repeated a continuation for $Collection." }
        $response = Invoke-AzRestMethod -Method GET -Path ([uri]$page.nextLink).PathAndQuery -ErrorAction Stop
        if ($response.StatusCode -in 401, 403) {
            throw [System.UnauthorizedAccessException]::new("The account cannot read Azure $Collection at $Scope.")
        }
        if ($response.StatusCode -ne 200) { throw "Azure $Collection paging failed (HTTP $($response.StatusCode))." }
        $page = $response.Content | ConvertFrom-Json -ErrorAction Stop
    }
}
