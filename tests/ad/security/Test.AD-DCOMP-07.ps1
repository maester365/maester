function Test-MtAdComputerDnsHostNameCount {
    <#
    .SYNOPSIS
    Counts computers with DNS host name configured.

    .DESCRIPTION
    DNS host names (dNSHostName attribute) are essential for proper Kerberos authentication
    and service principal name (SPN) registration. This test counts computers that have
    a DNS host name configured in Active Directory.

    Security Value:
    - DNS host names are required for proper Kerberos authentication
    - Missing DNS host names can cause authentication failures
    - Required for proper SPN registration
    - Important for service discovery and name resolution

    .EXAMPLE
    Test-MtAdComputerDnsHostNameCount

    Reports DNS host name coverage for review. With -RequireDnsHostName, fails if any
    computer is missing a DNS host name.

    .LINK
    https://maester.dev/docs/tests/AD-DCOMP-07
    #>
    [MaesterTest(
        Id = 'AD-DCOMP-07',
        Title = 'Computer DNS host name count should be investigated',
        Product = 'ad',
        Feature = 'computers',
        Area = 'infrastructure',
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
        # Require every computer to have a DNS host name instead of reporting coverage for review.
        [switch] $RequireDnsHostName = $false
    )

    Write-Verbose "Starting Test-MtAdComputerDnsHostNameCount"
    $adState = Get-MtADDomainState -Categories @('Computers')
    Write-Verbose "Retrieved AD state"

    if ($null -eq $adState -or $null -eq $adState.Computers) {
        throw 'Computer inventory is required to review DNS host names.'
    }
    Write-Verbose "Filtering/counting computer dns host name count"

    $computers = $adState.Computers
    if ($RequireDnsHostName -and (@($computers).Count -eq 0 -or @($computers | Where-Object { -not $_.PSObject.Properties['DnsHostName'] }).Count -gt 0)) {
        Add-MtTestResultDetail -Result 'Computer inventory is empty or DNS host names were not collected. The DNS host name baseline cannot be evaluated.' -Investigate
        return $null
    }

    # Count computers with and without DNS host name
    $computersWithDns = $computers | Where-Object { $_.dNSHostName -and $_.dNSHostName -ne '' }
    $computersWithoutDns = $computers | Where-Object { -not $_.dNSHostName -or $_.dNSHostName -eq '' }

    $withDnsCount = ($computersWithDns | Measure-Object).Count
    $withoutDnsCount = ($computersWithoutDns | Measure-Object).Count
    $totalComputers = ($computers | Measure-Object).Count

    $testResult = -not $RequireDnsHostName -or $withoutDnsCount -eq 0

    $result = "| Metric | Value |" + "`n"
    $result += "| --- | --- |" + "`n"
    $result += "| Total Computers | $totalComputers |" + "`n"
    $result += "| Computers with DNS Host Name | $withDnsCount |" + "`n"
    $result += "| Computers without DNS Host Name | $withoutDnsCount |" + "`n"

    if ($totalComputers -gt 0) {
        $percentage = [Math]::Round(($withDnsCount / $totalComputers) * 100, 2)
        $result += "| Percentage with DNS Host Name | $percentage% |" + "`n"
    }

    if ($withoutDnsCount -gt 0) {
        $result += "`n**Computers without DNS Host Name (Top 10):**" + "`n" + "`n"
        $result += "| Computer Name | Operating System |" + "`n"
        $result += "| --- | --- |" + "`n"

        foreach ($comp in $computersWithoutDns | Select-Object -First 10) {
            $name = [string]$comp.Name -replace '\|', '\|' -replace '[\r\n]', ' '
            $os = [string]$comp.OperatingSystem -replace '\|', '\|' -replace '[\r\n]', ' '
            $result += "| $name | $os |`n"
        }

        if ($withoutDnsCount -gt 10) {
            $result += "| ... and $($withoutDnsCount - 10) more | |" + "`n"
        }
    }
    Write-Verbose "Counts computed"

    $summary = 'DNS host name configuration has been analyzed. DNS host names are required for proper Kerberos authentication.'
    if ($RequireDnsHostName) {
        $summary = if ($testResult) {
            'Well done. Every computer account has a DNS host name set.'
        } else {
            "$withoutDnsCount computer accounts lack a DNS host name. Review provisioning or remove stale accounts after verifying they are no longer needed."
        }
    }
    $testResultMarkdown = "$summary`n`n%TestResult%"
    $testResultMarkdown = $testResultMarkdown -replace "%TestResult%", $result

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:(-not $RequireDnsHostName)
    Write-Verbose "Completed Test-MtAdComputerDnsHostNameCount"

    return $testResult
}
