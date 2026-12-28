function Test-MtCisaSpoDefaultSharingScope {
    <#
    .SYNOPSIS
    Checks the default sharing link type used by ScubaGear.

    .DESCRIPTION
    The default sharing scope SHALL be set to Specific People. MS.SHAREPOINT.2.1v1
    checks DefaultSharingLinkType. Separate SharePoint and OneDrive settings are informational.

    .EXAMPLE
    Test-MtCisaSpoDefaultSharingScope

    Returns true if DefaultSharingLinkType is Direct.

    .LINK
    https://maester.dev/docs/commands/Test-MtCisaSpoDefaultSharingScope
    #>
    [MaesterTest(
        Id = 'CISA.MS.SHAREPOINT.2.1',
        Title = 'File and folder default sharing scope SHALL be set to Specific People.',
        Product = 'sharepoint',
        Feature = 'sharing-links',
        Area = 'access-control',
        ResourceType = 'Tenant',
        Severity = 'Medium',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = ('T1048', 'T1213.002'),
        Control = 'cisa-scuba:MS.SHAREPOINT.2.1',
        Service = 'SharePointOnline',
        Author = 'Mynster9361',
        Contributor = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        $spoTenant = Get-MtSpo
    } catch {
        for ($failure = $_.Exception; $null -ne $failure; $failure = $failure.InnerException) {
            if ($failure.Response.StatusCode -in 401, 403 -or $failure.StatusCode -in 401, 403 -or
                $failure.GetType().FullName -eq 'Microsoft.SharePoint.Client.ServerUnauthorizedAccessException') {
                Add-MtTestResultDetail -SkippedBecause NotAuthorized -Result 'Skipped. Get-PnPTenant was denied access to SharePoint tenant settings.'
                return $null
            }
        }
        throw
    }

    # ScubaGear MS.SHAREPOINT.2.1v1 scores only DefaultSharingLinkType.
    $linkType = [string]$spoTenant.DefaultSharingLinkType
    $scopes = @{ Direct = 'SpecificPeople'; Internal = 'Organization'; AnonymousAccess = 'Anyone'; None = $null }
    if (-not $scopes.ContainsKey($linkType) -or $spoTenant.DefaultSharingLinkType -is [array]) {
        throw 'Get-PnPTenant returned a missing or unrecognized DefaultSharingLinkType.'
    }

    $testResult = $linkType -eq 'Direct'
    if ($testResult) {
        $testResultMarkdown = 'Well done. DefaultSharingLinkType is Direct, which is what this check reads, following ScubaGear.'
    } else {
        $testResultMarkdown = "DefaultSharingLinkType is $linkType. ScubaGear requires Direct."
    }

    # The service settings can override the default link without changing the v1 result.
    foreach ($prefix in 'Core', 'OneDrive') {
        $service = if ($prefix -eq 'Core') { 'SharePoint' } else { 'OneDrive' }
        $scope = [string]$spoTenant."${prefix}DefaultShareLinkScope"
        $existing = $spoTenant."${prefix}DefaultLinkToExistingAccess"
        if ($existing -is [bool] -and $existing) {
            $testResultMarkdown += " $service defaults to links for people with existing access, which this check does not evaluate."
            if ($scope -in 'SpecificPeople', 'Organization', 'Anyone' -and $scope -ne $scopes[$linkType]) {
                $testResultMarkdown += " This overrides the configured scope of $scope."
            }
        }
        if ($scope -notin 'SpecificPeople', 'Organization', 'Anyone', 'Uninitialized') {
            $testResultMarkdown += " The default link scope for $service is unavailable."
        } elseif ($existing -isnot [bool]) {
            $testResultMarkdown += " $service reports $scope, but its existing access setting is unavailable."
        } elseif (-not $existing -and $scope -ne 'Uninitialized' -and $scope -ne $scopes[$linkType]) {
            $testResultMarkdown += " $service has its own default link scope set to $scope, which this check does not evaluate."
        }
    }

    Add-MtTestResultDetail -Result $testResultMarkdown -Severity Medium

    return $testResult
}
