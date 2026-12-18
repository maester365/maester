function Test-MtAdComputerSidHistoryCount {
    <#
    .SYNOPSIS
    Counts computers with SID History set.

    .DESCRIPTION
    This test identifies computer objects that have SID History attributes populated.
    SID History is typically used during domain migrations to maintain access to resources
    in the source domain. Computers with SID History may indicate:
    - Migrated computer accounts
    - Potential security concerns if SID History contains SIDs from untrusted domains
    - Legacy configurations that should be reviewed

    .EXAMPLE
    Test-MtAdComputerSidHistoryCount

    Reports the SID History count for review. With -EnforceBaseline $true, fails if any
    computer has SID History set.

    .LINK
    https://maester.dev/docs/tests/AD-COMP-05
    #>
    [MaesterTest(
        Id = 'AD-COMP-05',
        Title = 'Computer SID History count should be retrievable',
        Product = 'ad',
        Feature = 'computers',
        Area = 'identity-lifecycle',
        ResourceType = 'Computer',
        Severity = 'Info',
        Mitre = 'T1134.005',
        Service = 'ActiveDirectory',
        Permission = ('ActiveDirectory:Ldap:computer:ReadProperty'),
        Author = 'soulemike'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Require zero computers with SID History set instead of reporting the count for review.
        [bool] $EnforceBaseline = $false
    )

    Write-Verbose "Starting Test-MtAdComputerSidHistoryCount"

    # Get AD domain state data (uses cached data if available)
    $adState = Get-MtADDomainState -Categories @('Computers')

    if ($null -eq $adState -or $null -eq $adState.Computers) { throw 'Computer inventory is required to review SID history.' }

    $computers = $adState.Computers
    if ($EnforceBaseline -and (@($computers).Count -eq 0 -or @($computers | Where-Object { -not $_.PSObject.Properties['SidHistory'] }).Count -gt 0)) {
        Add-MtTestResultDetail -Result 'Computer inventory is empty or SID History was not collected. The SID History baseline cannot be evaluated.' -Investigate
        return $null
    }

    # Count computers with SID History
    $computersWithSidHistory = $computers | Where-Object {
        $_.SIDHistory -and
        ($_.SIDHistory | Measure-Object).Count -gt 0
    }

    $sidHistoryCount = ($computersWithSidHistory | Measure-Object).Count
    $totalCount = ($computers | Measure-Object).Count

    $testResult = $sidHistoryCount -eq 0

    # Generate markdown results
    if ($totalCount -gt 0) {
        $percentage = if ($totalCount -gt 0) {
            [Math]::Round(($sidHistoryCount / $totalCount) * 100, 2)
        } else {
            0
        }

        $result = "| Metric | Value |" + "`n"
        $result += "| --- | --- |" + "`n"
        $result += "| Total Computers | $totalCount |" + "`n"
        $result += "| Computers with SID History | $sidHistoryCount |" + "`n"
        $result += "| SID History Percentage | $percentage% |" + "`n" + "`n"

        $summary = "$sidHistoryCount out of $totalCount computers ($percentage%) have SID History set."
        if ($EnforceBaseline) {
            $summary = if ($testResult) {
                'Well done. No computer accounts have SID History set.'
            } else {
                "$summary Confirm migration is complete and verify resource access before removing SID History."
            }
        }
        $testResultMarkdown = "$summary`n`n%TestResult%"
        $testResultMarkdown = $testResultMarkdown -replace "%TestResult%", $result
    } else {
        $testResultMarkdown = "Unable to retrieve Active Directory computer objects. Ensure you have appropriate permissions and the Active Directory module is installed."
    }

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:(-not $EnforceBaseline)

    return $testResult
}
