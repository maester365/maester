function Test-MtAdComputerCreatorSidCount {
    <#
    .SYNOPSIS
    Counts computers with the ms-ds-CreatorSid attribute set.

    .DESCRIPTION
    This test identifies computer objects that have the ms-ds-CreatorSid attribute populated.
    The CreatorSid attribute indicates which security principal created the computer account
    and can be useful for tracking and auditing purposes.

    .EXAMPLE
    Test-MtAdComputerCreatorSidCount

    Reports the CreatorSid count for review. With -EnforceBaseline $true, fails if any
    enabled computer has CreatorSid set.

    .LINK
    https://maester.dev/docs/tests/AD-COMP-03
    #>
    [MaesterTest(
        Id = 'AD-COMP-03',
        Title = 'Computer CreatorSid count should be retrievable',
        Product = 'ad',
        Feature = 'computers',
        Area = 'access-control',
        ResourceType = 'Computer',
        Severity = 'Info',
        Mitre = 'None',
        Service = 'ActiveDirectory',
        Permission = ('ActiveDirectory:Ldap:computer:ReadProperty'),
        Author = 'soulemike'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Require zero enabled computers with CreatorSid set instead of reporting the count for review.
        [bool] $EnforceBaseline = $false
    )

    Write-Verbose "Starting Test-MtAdComputerCreatorSidCount"

    # Get AD domain state data (uses cached data if available)
    $adState = Get-MtADDomainState -Categories @('Computers')

    if ($null -eq $adState -or $null -eq $adState.Computers) {
        throw 'Computer inventory is required to review CreatorSid.'
    }

    $computers = $adState.Computers
    if (@($computers).Count -eq 0 -or @($computers | Where-Object { -not $_.PSObject.Properties['CreatorSid'] }).Count -gt 0) {
        Add-MtTestResultDetail -Result 'CreatorSid is not collected in the cached computer inventory. This test cannot determine how many accounts have it.' -Investigate
        if ($EnforceBaseline) { return $null }
        return $false
    }
    if ($EnforceBaseline -and @($computers | Where-Object { $null -eq $_.Enabled }).Count -gt 0) {
        Add-MtTestResultDetail -Result 'Enabled state is missing for one or more computer accounts. The CreatorSid baseline cannot be evaluated.' -Investigate
        return $null
    }

    # Count enabled computers with CreatorSid attribute
    # CreatorSid is optional in the collected computer contract, so check whether it exists.
    $computersWithCreatorSid = $computers | Where-Object {
        $_.Enabled -eq $true -and
        $_.CreatorSid
    }

    $creatorSidCount = ($computersWithCreatorSid | Measure-Object).Count
    $enabledCount = ($computers | Where-Object { $_.Enabled -eq $true } | Measure-Object).Count
    $totalCount = ($computers | Measure-Object).Count

    $percentage = if ($enabledCount -gt 0) {
        [Math]::Round(($creatorSidCount / $enabledCount) * 100, 2)
    } else {
        0
    }

    $summary = "$creatorSidCount out of $enabledCount enabled computers ($percentage%) have CreatorSid set."
    if ($EnforceBaseline) {
        $summary = if ($creatorSidCount -eq 0) {
            'Well done. No enabled computer accounts have CreatorSid set.'
        } else {
            "$summary Review how these accounts were provisioned against your computer-join policy."
        }
    }
    $result = @"
$summary

| Metric | Value |
| --- | --- |
| Total Computers | $totalCount |
| Enabled Computers | $enabledCount |
| Computers with CreatorSid | $creatorSidCount |
| CreatorSid Percentage | $percentage% |
"@

    Add-MtTestResultDetail -Result $result -Investigate:(-not $EnforceBaseline)
    return (-not $EnforceBaseline -or $creatorSidCount -eq 0)
}
