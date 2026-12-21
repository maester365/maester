function Get-MtEntitlementManagementData {
    <#
    .SYNOPSIS
    Reads entitlement management data in batches and returns the responses keyed by ID.

    .DESCRIPTION
    The entitlement management checks share the same request URLs and Maester Graph cache.

    The objects are read in batches of 20, which fill the Graph cache: Invoke-MtGraphRequest caches each request
    of a batch like a single request and remembers a 404. Each object is then read on its own from the cache, which
    is how an answer is matched to its ID. A request that failed in its batch for another reason is sent again by
    itself, so a failure doesn't discard the other results.

    An object that could not be read has no entry in the result. With -ThrowUnlessNotFound only an object Graph did
    not find (404) is left out, and any other error is thrown. A caller that takes a missing entry for a deleted
    object uses it, so that an object it was not allowed to read is not reported as deleted.
    Supply ErrorsById to handle individual lookup failures without losing results for other objects.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]] $Id,

        [Parameter(Mandatory)]
        [ValidateSet('Policy', 'RoleScope', 'CatalogResource', 'Group', 'ApproverGroup', 'DeletedGroup')]
        [string] $Resource,

        [switch] $UseLegacyPackageUri,

        [switch] $ThrowUnlessNotFound,

        [hashtable] $ErrorsById
    )

    $BasePath = 'identityGovernance/entitlementManagement'
    $UriTemplate = switch ($Resource) {
        'Policy' { "$BasePath/accessPackageAssignmentPolicies?" + '$filter=accessPackage/id eq ''{0}''' }
        'RoleScope' { "$BasePath/accessPackages/{0}/accessPackageResourceRoleScopes?" + '$expand=accessPackageResourceScope' }
        'CatalogResource' { "$BasePath/accessPackageCatalogs/{0}/accessPackageResources" }
        'Group' { 'groups/{0}' }
        # Protect the inner '=' when Invoke-MtGraphRequest splits the query into name/value pairs.
        'ApproverGroup' { 'groups/{0}?$select=id,displayName&$expand=members($select%3Did,accountEnabled)' }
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
            # Without an ID the URL would be the collection, such as every group in the tenant.
            if ([string]::IsNullOrWhiteSpace($ObjectId)) { continue }
            $Uri = $UriTemplate -f $ObjectId
            if (!$IdByUri.ContainsKey($Uri)) {
                $IdByUri[$Uri] = $ObjectId
                $Uri
            }
        })

    $ResultsById = @{}
    if ($Uris.Count -eq 0) { return $ResultsById }

    # Invoke-MtGraphRequest caches each request of a batch like a single request and remembers a 404. So the
    # batches below fill the Graph cache, and the loop after them reads each object on its own without another
    # call to Graph. A batch stops at the first request that fails for another reason, after it has cached the
    # answers to the other requests it sent, so the objects go 20 at a time: a failed lookup then costs the
    # batching of its own 20 at most.
    $BatchSize = 20
    for ($Start = 0; $Start -lt $Uris.Count; $Start += $BatchSize) {
        $Batch = @($Uris[$Start..([Math]::Min($Start + $BatchSize, $Uris.Count) - 1)])
        # A single expansion is already one GET. Do not retry an unsupported expansion before falling back.
        if ($Batch.Count -eq 1 -and $Resource -eq 'ApproverGroup') { continue }
        try {
            $null = Invoke-MtGraphRequest -RelativeUri $Batch -ApiVersion beta -ErrorAction Stop
        } catch {
            Write-Verbose "Could not read every $Resource request of a batch. Reading the rest one by one: $_"
        }
    }

    foreach ($Uri in $Uris) {
        $ObjectId = $IdByUri[$Uri]
        try {
            # Answered from the cache. An object Graph did not find throws here without a call, and a request that
            # failed in its batch is sent again by itself.
            $Items = @(Invoke-MtGraphRequest -RelativeUri $Uri -ApiVersion beta -ErrorAction Stop)
        } catch {
            $FallbackUri = $FallbackTemplate -f $ObjectId
            if ($Resource -eq 'ApproverGroup' -and $_.Exception.Response.StatusCode -eq 400) {
                $FallbackUri = "groups/$ObjectId"
            }
            if ($FallbackUri -eq $Uri) {
                if ($null -ne $ErrorsById) { $ErrorsById[$ObjectId] = $_ }
                if ($ThrowUnlessNotFound -and !(Test-MtGraphNotFoundError -ErrorRecord $_)) { throw }
                Write-Verbose ("Could not retrieve {0}: {1}" -f $Uri, $_)
                continue
            }
            # When the shared URL differs, try the URL the check originally used.
            try {
                $Items = @(Invoke-MtGraphRequest -RelativeUri $FallbackUri -ApiVersion beta -ErrorAction Stop)
            } catch {
                if ($null -ne $ErrorsById) { $ErrorsById[$ObjectId] = $_ }
                if ($ThrowUnlessNotFound -and !(Test-MtGraphNotFoundError -ErrorRecord $_)) { throw }
                Write-Verbose ("Could not retrieve {0}: {1}" -f $FallbackUri, $_)
                continue
            }
        }

        # Some response shapes retain the collection envelope.
        if ($Items.Count -eq 1 -and $null -ne $Items[0].value) { $Items = @($Items[0].value) }
        $ResultsById[$ObjectId] = $Items
    }
    return $ResultsById
}
