function Test-MtAdDcSmbSigningEnabledCount {
    <#
    .SYNOPSIS
    Counts domain controllers that require SMB signing.

    .DESCRIPTION
    This test checks how many domain controllers require SMB signing (RequireSecuritySignature).
    SMB signing helps prevent man-in-the-middle attacks by ensuring the
    integrity of SMB communications. SMB 2 and later sign a session only when the client or the
    server requires it, and ignore EnableSecuritySignature, so signing must be required on all DCs.

    .EXAMPLE
    Test-MtAdDcSmbSigningEnabledCount

    Returns $true if all DCs require SMB signing, $false otherwise.

    .LINK
    https://maester.dev/docs/commands/Test-MtAdDcSmbSigningEnabledCount
    #>
    [MaesterTest(
        Id = 'AD-DC-04',
        Title = 'SMB signing should be required on all domain controllers',
        Product = 'ad',
        Feature = 'domain-controllers',
        Area = 'infrastructure',
        ResourceType = 'DomainController',
        Severity = 'High',
        UserImpact = 'Low',
        ImplementationCost = 'Low',
        Mitre = 'T1557',
        Control = 'nist-800-53-r5:SC-8',
        Service = 'ActiveDirectory',
        Permission = ('ActiveDirectory:Remoting:Microsoft.PowerShell', 'ActiveDirectory:Cim:root\Microsoft\Windows\SMB:MSFT_SmbServerConfiguration:Read'),
        Author = 'soulemike',
        Contributor = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Write-Verbose "Starting Test-MtAdDcSmbSigningEnabledCount"

    # Get AD domain state data (uses cached data if available)
    $adState = Get-MtADDomainState -Categories @('SmbConfigurations')

    # If unable to retrieve AD data, skip the test
    if ($null -eq $adState) {
        Add-MtTestResultDetail -SkippedBecause NotConnectedActiveDirectory
        return $null
    }

    $smbConfigs = $adState.SmbConfigurations

    # Check if SMB configuration data was collected
    if ($smbConfigs.Count -eq 0) {
        $testResultMarkdown = "Unable to retrieve SMB configuration from domain controllers. This may require administrative privileges on the DCs."
        Add-MtTestResultDetail -Result $testResultMarkdown
        return $null
    }

    # SMB 2 and later sign a session only when the client or the server requires it, and ignore
    # EnableSecuritySignature, so only RequireSecuritySignature decides.
    $notRequiredDCs = @($smbConfigs | Where-Object { $_.RequireSecuritySignature -ne $true })
    $signingRequiredCount = $smbConfigs.Count - $notRequiredDCs.Count

    # The collector leaves out a DC whose SMB configuration it could not read, so compare with the DC list:
    # a DC that was not read is not counted as compliant.
    $readDCNames = @($smbConfigs | ForEach-Object { [string]$_.DCName })
    $unreadDCs = @(@($adState.DomainControllers) | ForEach-Object {
            if ($_.DnsHostName) { [string]$_.DnsHostName } else { [string]$_.Name }
        } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and $readDCNames -notcontains $_ })

    # Test passes if all DCs require SMB signing; a DC that could not be read needs a manual review.
    $testResult = $notRequiredDCs.Count -eq 0
    $needsInvestigation = $testResult -and $unreadDCs.Count -gt 0

    # Generate markdown results
    $result = "| Metric | Value |" + "`n"
    $result += "| --- | --- |" + "`n"
    $result += "| Total DCs Checked | $($smbConfigs.Count) |" + "`n"
    $result += "| DCs with Signing Required | $signingRequiredCount |" + "`n"
    $result += "| DCs without Signing Required | $($notRequiredDCs.Count) |" + "`n"
    if ($unreadDCs.Count -gt 0) {
        $result += "| DCs not read | $($unreadDCs -join ', ') |" + "`n"
    }

    if ($needsInvestigation) {
        $testResultMarkdown = "ℹ️ SMB signing is required on the $($smbConfigs.Count) domain controller(s) that could be read, but the SMB configuration of $($unreadDCs.Count) domain controller(s) could not be read. Review those DCs manually.`n`n%TestResult%"
    } elseif ($testResult) {
        $testResultMarkdown = "✅ **Secure Configuration**: SMB signing is required on all $($smbConfigs.Count) domain controller(s).`n`n%TestResult%"
    } else {
        $result += "| DCs not requiring Signing | $($notRequiredDCs.DCName -join ', ') |" + "`n"
        $testResultMarkdown = "⚠️ **Security Warning**: SMB signing is not required on $($notRequiredDCs.Count) domain controller(s). SMB 2 and later only sign a session when the client or the server requires it, so these DCs accept unsigned sessions from clients that don't require signing.`n`n%TestResult%"
    }

    $testResultMarkdown = $testResultMarkdown -replace "%TestResult%", $result

    Add-MtTestResultDetail -Result $testResultMarkdown -Investigate:$needsInvestigation

    return $testResult
}
