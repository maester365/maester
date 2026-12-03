function Get-MtEntitlementManagementData {
    <#
    .SYNOPSIS
    Reads entitlement management data in batches and returns the responses keyed by ID.

    .DESCRIPTION
    The entitlement management checks share the same request URLs and Maester Graph cache.
    Individual requests handle failed batch lookups so a failure doesn't discard the other results.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]] $Id,

        [Parameter(Mandatory)]
        [ValidateSet('Policy', 'RoleScope', 'CatalogResource', 'Group', 'DeletedGroup')]
        [string] $Resource,

        [switch] $UseLegacyPackageUri
    )

    $BasePath = 'identityGovernance/entitlementManagement'
    $UriTemplate = switch ($Resource) {
        'Policy' { "$BasePath/accessPackageAssignmentPolicies?" + '$filter=accessPackage/id eq ''{0}''' }
        'RoleScope' { "$BasePath/accessPackages/{0}/accessPackageResourceRoleScopes?" + '$expand=accessPackageResourceScope' }
        'CatalogResource' { "$BasePath/accessPackageCatalogs/{0}/accessPackageResources" }
        'Group' { 'groups/{0}' }
        'DeletedGroup' { 'directory/deletedItems/{0}' }
    }

    $FallbackTemplate = $UriTemplate
    if ($UseLegacyPackageUri) {
        $FallbackTemplate = switch ($Resource) {
            'Policy' { "$BasePath/accessPackages/{0}/assignmentPolicies" }
            'RoleScope' { "$BasePath/accessPackages/{0}/accessPackageResourceRoleScopes?" + '$expand=accessPackageResourceRole,accessPackageResourceScope' }
            default { $UriTemplate }
        }
    }

    $IdByUri = @{}
    $Uris = @(foreach ($ObjectId in $Id) {
            $Uri = $UriTemplate -f $ObjectId
            if (!$IdByUri.ContainsKey($Uri)) {
                $IdByUri[$Uri] = $ObjectId
                $Uri
            }
        })

    $ResultsById = @{}
    if ($Uris.Count -eq 0) { return $ResultsById }

    $BatchFailed = $false
    try {
        $Responses = Invoke-MtGraphRequest -RelativeUri $Uris -ApiVersion beta -AsBatchMap -ErrorAction Stop
    } catch {
        Write-Verbose "Could not batch $Resource requests. Retrying individually: $_"
        $BatchFailed = $true
        $Responses = @{}
    }

    foreach ($Uri in $Uris) {
        $ObjectId = $IdByUri[$Uri]
        $Response = $Responses[$Uri]
        if ($Responses.ContainsKey($Uri) -and $Response -isnot [System.Management.Automation.ErrorRecord]) {
            $Items = $Response
        } elseif ($BatchFailed -or $Response -or $FallbackTemplate -ne $UriTemplate) {
            # When the shared URL differs, try the URL the check originally used.
            $FallbackUri = $FallbackTemplate -f $ObjectId
            try {
                $Items = @(Invoke-MtGraphRequest -RelativeUri $FallbackUri -ApiVersion beta -ErrorAction Stop)
            } catch {
                Write-Verbose ("Could not retrieve {0}: {1}" -f $FallbackUri, $_)
                continue
            }
        } else {
            continue
        }

        # Some response shapes retain the collection envelope.
        if ($Items.Count -eq 1 -and $null -ne $Items[0].value) { $Items = @($Items[0].value) }
        $ResultsById[$ObjectId] = $Items
    }
    return $ResultsById
}
